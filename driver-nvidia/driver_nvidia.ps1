# Atualiza sozinho o driver NVIDIA Game Ready (WHQL) quando o PC esta parado. Nunca reinicia o PC.
# Corre como SYSTEM pela tarefa "\KCU\Driver NVIDIA" (instalar.ps1). So descarrega de download.nvidia.com e so corre
# instaladores com assinatura valida da NVIDIA Corporation.
#   (nenhum)   tarefa: instala se houver versao nova e as condicoes se cumprirem (administrador)
#   -Ensaio    so verifica e diz o que faria (nao cria ponto de restauro, nao descarrega, nao instala)
#   -Estado    mostra versoes, estado e instaladores guardados
#   -Reverter  volta ao instalador anterior guardado (administrador; com o PC ocupado so com -Forcar)
# Config: config.json ao lado (copia do config.exemplo.json). Pausa: o ficheiro pausa.txt na pasta de dados.
# Codigos de saida: 0 nada a fazer ou instalado | 1 instalado, falta reiniciar | 2 adiado | 3 falha
param([switch]$Ensaio, [switch]$Estado, [switch]$Reverter, [switch]$Forcar, [string]$Config = (Join-Path $PSScriptRoot 'config.json'))
$ErrorActionPreference = 'Stop'
$script:Cult = [Globalization.CultureInfo]::InvariantCulture

# ---------------------------------------------------------------- funcoes puras (testadas no teste.ps1)
function ConvertFrom-NvLookup($Resposta) {
  # resposta do servico de procura de drivers da NVIDIA (sem documentacao): fora do formato esperado = erro, e sem lista nao se instala nada
  $n = 0
  if (-not $Resposta -or -not [int]::TryParse("$($Resposta.Success)", [ref]$n) -or $n -lt 1 -or -not @($Resposta.IDS).Count) { throw 'resposta do servico da NVIDIA vazia ou com outro formato' }
  foreach ($i in @($Resposta.IDS)) {
    $d = $i.downloadInfo
    $v = $null
    if (-not [version]::TryParse([string]$d.Version, [ref]$v)) { throw "versao invalida na resposta: $($d.Version)" }
    $data = [datetime]::ParseExact(([string]$d.ReleaseDateTime).Trim(), 'ddd MMM d, yyyy', $script:Cult)
    $url = [string]$d.DownloadURL
    if ($url -notmatch '^https://(us|international)\.download\.nvidia\.com/.+\.exe$') { throw "endereco de descarga inesperado: $url" }
    # a assinatura so diz "NVIDIA": o nome do ficheiro tem de ser o desta versao (o -Reverter tambem le a versao do nome)
    if ((Split-Path $url -Leaf) -notlike "$($d.Version)-*") { throw "o ficheiro nao corresponde a versao $($d.Version): $url" }
    $bytes = $null  # a NVIDIA anuncia em unidades decimais (1.04 GB = 1 040 000 000 bytes, aproximado)
    if ([string]$d.DownloadURLFileSize -match '^([\d.]+)\s*(GB|MB)$') { $bytes = [double]::Parse($Matches[1], $script:Cult) * $(if ($Matches[2] -eq 'GB') { 1e9 } else { 1e6 }) }
    [pscustomobject]@{ Versao = $v; Texto = [string]$d.Version; Nome = [uri]::UnescapeDataString([string]$d.Name); Data = $data
                       Whql = "$($d.IsWHQL)" -eq '1'; Beta = "$($d.IsBeta)" -eq '1'; Url = $url; Notas = [string]$d.DetailsURL; Bytes = $bytes }
  }
}

function Select-NvVersao($Lista, [version]$Instalada, [int]$DiasEspera = 0, [string[]]$Recusadas = @(), [datetime]$Agora = (Get-Date)) {
  # a mais nova Game Ready WHQL (sem beta nem hotfix) acima da instalada, nao recusada, com os dias de espera cumpridos; $null = nada a fazer
  @($Lista | Where-Object { $_.Whql -and -not $_.Beta -and $_.Nome -eq 'GeForce Game Ready Driver' -and $_.Versao -gt $Instalada -and
      @($Recusadas) -notcontains $_.Texto -and ($Agora.Date - $_.Data.Date).TotalDays -ge $DiasEspera } | Sort-Object Versao -Descending) | Select-Object -First 1
}

function Get-NvJogosAbertos($Processos, [string[]]$Pastas, [string[]]$Excecoes) {
  # processos com o .exe dentro de uma pasta de jogos (launchers e afins ficam de fora pelas excecoes)
  foreach ($p in @($Processos)) {
    $c = [string]$p.Path
    if (-not $c) { continue }
    if (@($Excecoes | Where-Object { $_ -and $c.IndexOf($_, [StringComparison]::OrdinalIgnoreCase) -ge 0 }).Count) { continue }
    if (@($Pastas | Where-Object { $_ -and $c.StartsWith($_.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) }).Count) { $p.Name }
  }
}

function Get-NvBloqueios($F, $Cfg) {
  # $F = factos lidos do PC (Get-NvFactos); devolve os motivos para NAO instalar agora (vazio = pode instalar)
  $m = @()
  if ($F.Pausa) { $m += 'existe o ficheiro de pausa (pausa.txt)' }
  $g = @($F.GpuAmostras)
  if ($g.Count -lt [int]$Cfg.gpu_amostras) { $m += 'nao consegui medir a placa grafica (nvidia-smi)' }
  elseif (@($g | Where-Object { $_ -ge [int]$Cfg.gpu_max_pct }).Count) { $m += "placa grafica ocupada ($($g -join '/') %, limite $($Cfg.gpu_max_pct) %)" }
  foreach ($p in @($F.Bloqueio)) { if ($p) { $m += "aberto: $p" } }
  if ($null -ne $F.LivreGB -and ($F.LivreGB - $F.PrecisaGB) -lt [double]$Cfg.livre_min_gb) {
    $m += "pouco espaco: $([math]::Round($F.LivreGB, 1)) GB livres, preciso de $([math]::Round($F.PrecisaGB, 1)) GB + $($Cfg.livre_min_gb) GB de margem"
  }
  if ($F.RestauroAtivo -eq $false) { $m += 'o Restauro do Sistema esta desligado (sem ponto de restauro nao instalo)' }
  $m
}

function Format-NvVersao([version]$V) { '{0}.{1:D2}' -f $V.Major, $V.Minor }  # [version]'621.01' fica 621.1: o texto da NVIDIA tem sempre 2 casas

function Get-NvResultadoSetup([int]$Codigo) {
  # guia oficial da NVIDIA: 0 = sucesso, 1 = sucesso mas falta reiniciar, outro = falha
  switch ($Codigo) { 0 { 'ok' } 1 { 'reiniciar' } default { 'falha' } }
}

function Test-NvAssinatura($Assinatura) {
  [bool]($Assinatura -and "$($Assinatura.Status)" -eq 'Valid' -and [string]$Assinatura.SignerCertificate.Subject -match '(^|,\s*)O="?NVIDIA Corporation"?(,|$)')
}

function Get-NvVersaoFicheiro([string]$F) { $v = $null; if ((Split-Path $F -Leaf) -match '^(\d+\.\d+)-') { [void][version]::TryParse($Matches[1], [ref]$v) }; $v }

function Select-NvGuardar([string[]]$Ficheiros, [string[]]$Manter, [int]$Quantos = 2) {
  # instaladores a apagar: fica o que esta em $Manter e, se sobrar lugar, os de versao mais alta
  $ordem = @(@($Ficheiros) | Sort-Object @{ e = { if (@($Manter) -contains $_) { 0 } else { 1 } } }, @{ e = { $v = Get-NvVersaoFicheiro $_; if ($v) { $v } else { [version]'0.0' } }; Descending = $true })
  @($ordem | Select-Object -Skip $Quantos)
}

function Select-NvReverter([string[]]$Ficheiros, [version]$Atual) {
  # -Reverter: o instalador guardado com a versao mais alta abaixo da instalada ($null = nenhum)
  @(foreach ($f in @($Ficheiros | Where-Object { $_ })) { $v = Get-NvVersaoFicheiro $f; if ($v -and $v -lt $Atual) { [pscustomobject]@{ v = $v; f = $f } } }) |
    Sort-Object v -Descending | Select-Object -First 1 | ForEach-Object { $_.f }
}

# dot-source (teste): so as funcoes acima
if ($MyInvocation.InvocationName -eq '.') { return }

# erro sem catch: sem isto o powershell -File saia com 1 ("falta reiniciar") e sem aviso
trap {
  $m = $_.Exception.Message
  try { Log "falha: $m" } catch { Write-Host "falha: $m" }  # erro antes de o Log existir (config em falta)
  try { if (-not $Estado) { Add-NvAviso "Parou: $m"; Send-NvAvisos } } catch { }
  exit 3
}
$inicio = Get-Date

# ---------------------------------------------------------------- leitura do PC
if (-not (Test-Path $Config)) { throw "falta $Config (copia o config.exemplo.json e poe o psid e o pfid da tua placa)" }
$cfg = [IO.File]::ReadAllText($Config, [Text.Encoding]::UTF8) | ConvertFrom-Json
if (-not $cfg.psid -or -not $cfg.pfid) { throw 'faltam o psid e o pfid no config.json (ver o README)' }
$dados = if ($cfg.pasta_dados) { $cfg.pasta_dados } else { Join-Path $env:ProgramData 'kcu-driver-nvidia' }
$pastaInst = Join-Path $dados 'instaladores'
$estadoF = Join-Path $dados 'estado.json'
$logF = Join-Path $dados 'driver-nvidia.log'
$pausaF = Join-Path $dados 'pausa.txt'
$smi = Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'

function Log([string]$t) {
  $l = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $(if ($Ensaio) { '[ensaio] ' })$t"
  # Write-Host e nao Write-Output: as funcoes que devolvem listas chamam Log e o texto nao pode entrar no resultado
  if (-not ($Ensaio -or $Estado)) { try { $l | Out-File $logF -Append -Encoding utf8 } catch { } }
  Write-Host $l
}

function Read-NvEstado {
  $e = @{ recusadas = @(); falhas = @{} }
  if (Test-Path $estadoF) {
    try { ([IO.File]::ReadAllText($estadoF, [Text.Encoding]::UTF8) | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $e[$_.Name] = $_.Value } } catch { }
  }
  $e.recusadas = @($e.recusadas | Where-Object { $_ })
  $f = @{}; if ($e.falhas -is [pscustomobject]) { $e.falhas.PSObject.Properties | ForEach-Object { $f[$_.Name] = [int]$_.Value } } elseif ($e.falhas -is [hashtable]) { $f = $e.falhas }
  $e.falhas = $f
  $e
}
function Save-NvEstado($E) {
  if ($Ensaio) { return }
  New-Item -ItemType Directory -Force $dados | Out-Null
  [IO.File]::WriteAllText("$estadoF.tmp", ($E | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
  Move-Item "$estadoF.tmp" $estadoF -Force
}

function Get-NvInstalada {
  $ErrorActionPreference = 'Continue'  # PowerShell 5.1: com Stop, uma linha do nvidia-smi no stderr lanca erro mesmo com 2>$null
  $v = $null
  $t = (& $smi --query-gpu=driver_version --format=csv,noheader 2>$null | Select-Object -First 1)
  if (-not [version]::TryParse("$t".Trim(), [ref]$v)) { throw "nao consegui ler a versao do driver com o nvidia-smi ($t)" }
  $v
}

function Get-NvLista {
  $os = if ($cfg.osid) { $cfg.osid } else { 135 }
  $u = "https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php?func=DriverManualLookup&psid=$($cfg.psid)&pfid=$($cfg.pfid)&osID=$os&languageCode=1033&dch=1&sort1=0&numberOfResults=5&isWHQL=1"
  @(ConvertFrom-NvLookup (Invoke-RestMethod $u -TimeoutSec 30 -UserAgent 'kcu-automaticos'))
}

function Get-NvGpuAmostras([int]$N) {
  $ErrorActionPreference = 'Continue'  # leitura falhada = amostra em falta, e isso ja bloqueia
  @(for ($k = 1; $k -le $N; $k++) {
    $v = "$(& $smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>$null | Select-Object -First 1)".Trim()
    if ($v -match '^\d+$') { [int]$v }
    if ($k -lt $N) { Start-Sleep 2 }
  })
}

function Get-NvBibliotecasSteam([string]$Vdf) {
  if (-not $Vdf -or -not (Test-Path $Vdf)) { return }
  foreach ($l in Get-Content $Vdf) { if ($l -match '^\s*"path"\s+"(.+)"\s*$') { (Join-Path ($Matches[1] -replace '\\\\', '\') 'steamapps\common') } }
}

function Get-NvRestauroAtivo {
  # RPSessionInterval = 0 quando o Restauro do Sistema esta desligado; sem a chave nao se sabe ($null)
  $r = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -ErrorAction SilentlyContinue
  if ($null -eq $r -or $null -eq $r.RPSessionInterval) { return $null }
  ([int]$r.RPSessionInterval -ge 1) -and ([int]$r.DisableSR -ne 1)
}

function Get-NvFactos([double]$PrecisaGB) {
  $procs = @(Get-CimInstance Win32_Process | Select-Object Name, @{ n = 'Path'; e = { $_.ExecutablePath } })
  $pastas = @($cfg.pastas_jogos) + @(Get-NvBibliotecasSteam $cfg.steam_bibliotecas)
  $bloq = @(Get-NvJogosAbertos $procs $pastas @($cfg.excecoes_jogos))
  foreach ($n in @($cfg.processos_bloqueio)) { foreach ($p in @($procs | Where-Object { $_.Name -eq "$n.exe" })) { $bloq += $p.Name } }
  $disco = Get-PSDrive ($dados.Substring(0, 1)) -ErrorAction SilentlyContinue
  [pscustomobject]@{
    Pausa = [bool](Test-Path $pausaF); GpuAmostras = @(Get-NvGpuAmostras ([int]$cfg.gpu_amostras)); Bloqueio = @($bloq | Select-Object -Unique)
    LivreGB = $(if ($disco) { $disco.Free / 1GB } else { $null }); PrecisaGB = $PrecisaGB; RestauroAtivo = (Get-NvRestauroAtivo)
  }
}

function Test-NvAdmin { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }

# ---------------------------------------------------------------- acoes (nunca em -Ensaio)
function New-NvPontoRestauro([string]$Descricao) {
  # com um ponto das ultimas 24 h o Windows nao cria outro (so avisa): conta o que ja existe
  try { Checkpoint-Computer -Description $Descricao -RestorePointType DEVICE_DRIVER_INSTALL -WarningAction SilentlyContinue -ErrorAction Stop } catch { Log "Checkpoint-Computer: $($_.Exception.Message)" }
  $lim = (Get-Date).AddHours(-24)
  @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Where-Object { $_.ConvertToDateTime($_.CreationTime) -gt $lim }).Count -gt 0
}

function Get-NvInstalador($Entrada) {
  New-Item -ItemType Directory -Force $pastaInst | Out-Null
  $dest = Join-Path $pastaInst (Split-Path $Entrada.Url -Leaf)
  if (-not (Test-Path $dest)) {
    $tmp = "$dest.parcial"; Remove-Item $tmp -ErrorAction SilentlyContinue
    $ProgressPreference = 'SilentlyContinue'  # no PowerShell 5.1 a barra de progresso torna a descarga muito lenta
    Invoke-WebRequest -UseBasicParsing $Entrada.Url -OutFile $tmp -TimeoutSec 3600 -UserAgent 'kcu-automaticos'
    Move-Item $tmp $dest
  }
  $dest
}

function Test-NvFicheiro([string]$Ficheiro, $Entrada) {
  # '' = bom; senao o motivo. A NVIDIA nao publica SHA256: vale a assinatura Authenticode + o tamanho anunciado
  $s = Get-AuthenticodeSignature $Ficheiro
  if (-not (Test-NvAssinatura $s)) { return "assinatura invalida ($($s.Status); $($s.SignerCertificate.Subject))" }
  $b = (Get-Item $Ficheiro).Length
  if ($Entrada.Bytes -and [math]::Abs($b - $Entrada.Bytes) / $Entrada.Bytes -gt 0.02) { return "tamanho $([math]::Round($b / 1e6)) MB, anunciado $([math]::Round($Entrada.Bytes / 1e6)) MB" }
  ''
}

function Invoke-NvSetup([string]$Ficheiro, [string]$Registo) {
  New-Item -ItemType Directory -Force $Registo | Out-Null
  # sem -clean (apagaria os perfis do painel); -noreboot e -noeula nao vem da documentacao oficial (so o -s e os codigos)
  $p = Start-Process $Ficheiro -ArgumentList '-s', '-noreboot', '-noeula', "-log:$Registo", '-loglevel:6' -PassThru -WindowStyle Hidden
  $null = $p.Handle  # PowerShell 5.1: sem isto o ExitCode pode vir vazio
  if (-not $p.WaitForExit(60 * 60 * 1000)) { return -999 }  # nao se mata o setup a meio: e pior do que o deixar acabar
  [int]$p.ExitCode
}

# ---------------------------------------------------------------- avisos no Discord (opcional)
$script:avisos = @()
function Add-NvAviso([string]$Texto) { $script:avisos += $Texto }
function Send-NvAvisos {
  if (-not $script:avisos.Count) { return }
  $t = "**Driver NVIDIA ($env:COMPUTERNAME)**`n" + (($script:avisos | ForEach-Object { "- $_" }) -join "`n")
  $t = $t.Substring(0, [Math]::Min(1900, $t.Length))
  if ($Ensaio) { Write-Output "--- aviso que seria enviado:`n$t"; return }
  # a tarefa corre como SYSTEM: a variavel tem de estar ao nivel da maquina (ver o README)
  $url = [Environment]::GetEnvironmentVariable('KCU_DISCORD_WEBHOOK', 'Machine')
  if (-not $url) { $url = [Environment]::GetEnvironmentVariable('KCU_DISCORD_WEBHOOK', 'User') }
  if (-not $url) { Log 'sem KCU_DISCORD_WEBHOOK: aviso so no registo'; return }
  try {
    $corpo = @{ content = $t; username = 'KCU Driver NVIDIA'; allowed_mentions = @{ parse = @() } } | ConvertTo-Json -Compress
    Invoke-RestMethod $url -Method Post -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($corpo)) -TimeoutSec 20 | Out-Null
  } catch { Log "Discord falhou: $($_.Exception.Message)" }
}
function Exit-Nv([int]$Codigo) { Send-NvAvisos; exit $Codigo }

# ---------------------------------------------------------------- -Estado
$est = Read-NvEstado
if ($Estado) {
  "Placa:       psid=$($cfg.psid) pfid=$($cfg.pfid)"
  try { "Instalada:   $(Format-NvVersao (Get-NvInstalada))" } catch { "Instalada:   $($_.Exception.Message)" }
  try { $l = Get-NvLista; "Disponiveis: " + (($l | ForEach-Object { "$($_.Texto) ($($_.Data.ToString('dd/MM/yyyy')))" }) -join ', ') } catch { "Disponiveis: $($_.Exception.Message)" }
  "Pausa:       $(if (Test-Path $pausaF) { "SIM ($pausaF)" } else { "nao (para pausar: criar $pausaF)" })"
  "Estado:      $(if (Test-Path $estadoF) { [IO.File]::ReadAllText($estadoF) -replace '\s+', ' ' } else { '(ainda sem estado.json)' })"
  "Instaladores guardados:"; Get-ChildItem $pastaInst -Filter '*.exe' -ErrorAction SilentlyContinue | ForEach-Object { "  $($_.Name) $([math]::Round($_.Length / 1e9, 2)) GB" }
  "Fim do registo:"; Get-Content $logF -Tail 8 -ErrorAction SilentlyContinue | ForEach-Object { "  $_" }
  exit 0
}

# ---------------------------------------------------------------- tranca: a tarefa, uma corrida a mao e o -Reverter nunca ao mesmo tempo
if (-not $Ensaio) {
  $tem = $false
  try { $script:Tranca = New-Object Threading.Mutex($false, 'Global\KCU-DriverNVIDIA'); $tem = $script:Tranca.WaitOne(0) }
  catch [Threading.AbandonedMutexException] { $tem = $true }  # a corrida anterior morreu sem a largar
  catch { }  # sem acesso a tranca = foi criada pela tarefa (SYSTEM), que esta a correr
  if (-not $tem) { Log 'outra corrida do script a decorrer: saio sem mudar nada'; exit 2 }
}

# ---------------------------------------------------------------- -Reverter
if ($Reverter) {
  $atualV = Get-NvInstalada; $atual = Format-NvVersao $atualV
  $candF = Select-NvReverter @(Get-ChildItem $pastaInst -Filter '*.exe' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) $atualV
  if (-not $candF) { Log "sem instalador anterior a $atual em $pastaInst. Alternativas: Gestor de Dispositivos > Reverter controlador, ou o ponto de restauro."; exit 3 }
  $candT = (Split-Path $candF -Leaf) -replace '-.*$'
  Log "reverter: $atual -> $candT com $(Split-Path $candF -Leaf)"
  $b = @(Get-NvBloqueios (Get-NvFactos 0) $cfg)
  if ($b.Count -and -not $Forcar) { Log ('nao reverto agora: ' + ($b -join '; ') + ' (para reverter mesmo assim: -Forcar)'); exit 2 }
  if ($Ensaio) { Log "faria: verificar a assinatura, correr o setup -s -noreboot -noeula, recusar $atual daqui em diante"; exit 0 }
  if (-not (Test-NvAdmin)) { Log 'precisa de administrador'; exit 3 }
  $sig = Get-AuthenticodeSignature $candF
  if (-not (Test-NvAssinatura $sig)) { Log "assinatura invalida em ${candF}: $($sig.Status)"; exit 3 }
  $cod = Invoke-NvSetup $candF (Join-Path $dados "registo-$candT-reverter")
  $res = Get-NvResultadoSetup $cod
  $est.recusadas = @(@($est.recusadas) + "$atual" | Select-Object -Unique)  # a tarefa nao volta a instalar esta versao (so uma mais nova)
  $est.pendente = $null; Save-NvEstado $est
  Add-NvAviso "Revertido $atual -> ${candT}: setup codigo $cod ($res). A $atual fica recusada; a tarefa so instala uma versao mais nova."
  Exit-Nv $(if ($res -eq 'falha') { 3 } elseif ($res -eq 'reiniciar') { 1 } else { 0 })
}

# ---------------------------------------------------------------- tarefa (e -Ensaio)
$admin = Test-NvAdmin
if (-not $Ensaio -and -not $admin) { Log 'precisa de administrador (a tarefa corre como SYSTEM); para ver sem mudar nada: -Ensaio'; exit 3 }
$instalada = Get-NvInstalada; $inst = Format-NvVersao $instalada
Log "instalada $inst"

# confirmacao depois do reinicio (o setup pediu reinicio na corrida anterior)
if ($est.pendente -and -not $Ensaio) {
  if ((Get-CimInstance Win32_OperatingSystem).LastBootUpTime -gt [datetime]::Parse([string]$est.pendente.quando, $script:Cult)) {
    if ($inst -eq [string]$est.pendente.versao) { Add-NvAviso "Depois do reinicio o driver $inst esta ativo." }
    else { Add-NvAviso "Depois do reinicio continua o $inst (esperado $($est.pendente.versao))." }
    $est.pendente = $null; Save-NvEstado $est
  }
}

try { $lista = Get-NvLista; $est.consulta_falha_desde = $null }
catch {
  Log "consulta falhou: $($_.Exception.Message)"
  if (-not $est.consulta_falha_desde) { $est.consulta_falha_desde = (Get-Date).ToString('o', $script:Cult) }
  $dias = ((Get-Date) - [datetime]::Parse([string]$est.consulta_falha_desde, $script:Cult)).TotalDays
  if ($dias -ge [int]$cfg.dias_ate_avisar_bloqueio -and $est.consulta_avisada -ne (Get-Date).ToString('yyyy-MM-dd')) {
    Add-NvAviso "Ha $([int]$dias) dias que o servico da NVIDIA nao responde como esperado: $($_.Exception.Message)"
    $est.consulta_avisada = (Get-Date).ToString('yyyy-MM-dd')
  }
  Save-NvEstado $est; Exit-Nv 3
}
Log ('disponiveis: ' + (($lista | ForEach-Object { "$($_.Texto) ($($_.Data.ToString('dd/MM')))" }) -join ', '))

$nova = Select-NvVersao $lista $instalada ([int]$cfg.dias_espera) @($est.recusadas)
if (-not $nova) {
  Log "nada a fazer: $inst e a mais nova Game Ready WHQL aceite$(if (@($est.recusadas).Count) { " (recusadas: $($est.recusadas -join ', '))" })"
  if ($est.detetada) { $est.detetada = $null; $est.detetada_desde = $null; Save-NvEstado $est }
  Exit-Nv 0
}
Log "nova: $($nova.Texto) de $($nova.Data.ToString('dd/MM/yyyy')) ($([math]::Round($nova.Bytes / 1e9, 2)) GB) notas: $($nova.Notas)"
if ($est.detetada -ne $nova.Texto) { $est.detetada = $nova.Texto; $est.detetada_desde = (Get-Date).ToString('o', $script:Cult); $est.bloqueio_avisado = $null }

# instalador da versao atual, para poder voltar atras (se ainda nao estiver guardado)
$atualE = $lista | Where-Object { $_.Texto -eq $inst } | Select-Object -First 1
if (-not $atualE) { $atualE = [pscustomobject]@{ Texto = $inst; Url = ($nova.Url -replace [regex]::Escape($nova.Texto), $inst); Bytes = $null } }  # padrao observado, sem documentacao
$atualF = Join-Path $pastaInst (Split-Path $atualE.Url -Leaf)
$precisa = (($nova.Bytes, 1.1e9 | Measure-Object -Maximum).Maximum / 1GB) + $(if (Test-Path $atualF) { 0 } else { (($atualE.Bytes, 1.1e9 | Measure-Object -Maximum).Maximum / 1GB) })

$f = Get-NvFactos $precisa
$bloq = @(Get-NvBloqueios $f $cfg)
if ($Ensaio) {
  Log ("placa grafica: $($f.GpuAmostras -join '/') %; restauro: $(if ($null -eq $f.RestauroAtivo) { 'por verificar' } elseif ($f.RestauroAtivo) { 'ligado' } else { 'DESLIGADO' }); " +
       "espaco em $($dados.Substring(0, 2)) $([math]::Round($f.LivreGB, 1)) GB (preciso de $([math]::Round($precisa, 1)) GB)")
  if (-not $admin) { Log 'nota: sem administrador; como SYSTEM a tarefa ve os caminhos de todos os processos e cria o ponto de restauro' }
}
if ($bloq.Count) {
  Log ('adiado: ' + ($bloq -join '; '))
  $dias = ((Get-Date) - [datetime]::Parse([string]$est.detetada_desde, $script:Cult)).TotalDays
  if ($est.nova_avisada -ne $nova.Texto) {
    Add-NvAviso "Saiu o $($nova.Texto) ($($nova.Data.ToString('dd/MM/yyyy')), notas: $($nova.Notas)), instalado o $inst. Instalo quando o PC estiver parado e livre. Agora nao: $($bloq -join '; ')."
    $est.nova_avisada = $nova.Texto
  } elseif ($dias -ge [int]$cfg.dias_ate_avisar_bloqueio -and (-not $est.bloqueio_avisado -or ((Get-Date) - [datetime]::Parse([string]$est.bloqueio_avisado, $script:Cult)).TotalDays -ge [int]$cfg.dias_ate_avisar_bloqueio)) {
    Add-NvAviso "Ha $([int]$dias) dias que o $($nova.Texto) espera. Ultimo motivo: $($bloq -join '; ')"
    $est.bloqueio_avisado = (Get-Date).ToString('o', $script:Cult)
  }
  if (-not $Ensaio) { Save-NvEstado $est; Exit-Nv 2 }
}

if ($Ensaio) {
  if ($bloq.Count) { Log 'a serio: adiava para a proxima corrida (saida 2); quando as condicoes se cumprirem faz:' } else { Log 'condicoes cumpridas: a serio instalava agora' }
  Log "faria 1: ponto de restauro 'Driver NVIDIA $($nova.Texto)' e confirmar que existe um com menos de 24 h"
  Log "faria 2: guardar o instalador atual $(Split-Path $atualE.Url -Leaf) $(if (Test-Path $atualF) { '(ja guardado)' } else { '(descarregar)' })"
  Log "faria 3: descarregar $($nova.Url) para $pastaInst, verificar assinatura NVIDIA Corporation e tamanho ($([math]::Round($nova.Bytes / 1e6)) MB)"
  Log 'faria 4: voltar a ver as condicoes (adia se mudaram ou se a corrida ja levar 60 min)'
  Log "faria 5: correr $(Split-Path $nova.Url -Leaf) -s -noreboot -noeula (0 = ok, 1 = falta reiniciar, outro = falha; espera ate 60 min)"
  Log "faria 6: guardar $($cfg.instaladores_guardar) instaladores e 4 registos, avisar no Discord"
  Exit-Nv $(if ($bloq.Count) { 2 } else { 0 })
}

# ---- a serio
if (-not (New-NvPontoRestauro "Driver NVIDIA $($nova.Texto)")) { throw 'nao ha ponto de restauro das ultimas 24 h e nao consegui criar um' }
$extra = @()
try {
  $atualF = Get-NvInstalador $atualE
  $r = Test-NvFicheiro $atualF $atualE
  if ($r) { Remove-Item $atualF -Force; $extra += "instalador do $inst nao guardado ($r)" }
} catch { $extra += "instalador do $inst nao guardado: $($_.Exception.Message)"; $atualF = $null }
$novoF = Get-NvInstalador $nova
$r = Test-NvFicheiro $novoF $nova
if ($r) { Remove-Item $novoF -Force; Add-NvAviso "Instalador do $($nova.Texto) recusado e apagado: $r. Nada foi instalado."; Save-NvEstado $est; Exit-Nv 3 }
# as descargas podem demorar: alguem comecou a jogar entretanto? ver outra vez antes do setup
$bloq = @(Get-NvBloqueios (Get-NvFactos 0) $cfg)
if (((Get-Date) - $inicio).TotalMinutes -gt 60) { $bloq += 'a corrida ja leva mais de 60 min (descargas lentas)' }
if ($bloq.Count) { Log ('adiado antes do setup (os instaladores ficam guardados): ' + ($bloq -join '; ')); Save-NvEstado $est; Exit-Nv 2 }
$registo = Join-Path $dados "registo-$($nova.Texto)"
Log "setup $($nova.Texto) a correr"
$cod = Invoke-NvSetup $novoF $registo
$res = Get-NvResultadoSetup $cod
Log "setup terminou: codigo $cod ($res)"
$depois = $null; try { $depois = Format-NvVersao (Get-NvInstalada) } catch { }
if ($res -eq 'falha') {
  $est.falhas["$($nova.Texto)"] = [int]$est.falhas["$($nova.Texto)"] + 1
  if ($est.falhas["$($nova.Texto)"] -ge 2) { $est.recusadas = @(@($est.recusadas) + $nova.Texto | Select-Object -Unique) }
  Add-NvAviso ("Setup do $($nova.Texto) terminou com codigo $cod$(if ($cod -eq -999) { ' (ainda a correr passados 60 min)' }). Driver ativo: $depois. Registo em $registo." +
    $(if ($est.falhas["$($nova.Texto)"] -ge 2) { ' Falhou 2 vezes: esta versao fica recusada.' } else { ' Tenta outra vez na proxima corrida.' }))
} else {
  $est.anterior = [ordered]@{ versao = $inst; ficheiro = $atualF }
  $est.instalada = [ordered]@{ versao = $nova.Texto; quando = (Get-Date).ToString('o', $script:Cult); codigo = $cod }
  $est.detetada = $null; $est.detetada_desde = $null
  if ($res -eq 'reiniciar') { $est.pendente = [ordered]@{ versao = $nova.Texto; quando = (Get-Date).ToString('o', $script:Cult) } }
  Add-NvAviso ("$inst -> $($nova.Texto) ($($nova.Data.ToString('dd/MM/yyyy'))). Setup: codigo $cod$(if ($res -eq 'reiniciar') { ' (falta reiniciar; o PC nao reinicia sozinho)' }). Ativo agora: $depois. Notas: $($nova.Notas)" +
    $(if ($extra.Count) { ' ' + ($extra -join '; ') + '.' } else { '' }))
}
# limpeza tambem quando falha; o novo fica para tentar outra vez
Select-NvGuardar @(Get-ChildItem $pastaInst -Filter '*.exe' | ForEach-Object { $_.FullName }) @($novoF, $atualF) ([int]$cfg.instaladores_guardar) |
  ForEach-Object { Remove-Item $_ -Force -ErrorAction SilentlyContinue; Log "apagado instalador antigo: $(Split-Path $_ -Leaf)" }
Get-ChildItem $dados -Directory -Filter 'registo-*' | Sort-Object LastWriteTime -Descending | Select-Object -Skip 4 | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Save-NvEstado $est
Exit-Nv $(if ($res -eq 'falha') { 3 } elseif ($res -eq 'reiniciar') { 1 } else { 0 })
