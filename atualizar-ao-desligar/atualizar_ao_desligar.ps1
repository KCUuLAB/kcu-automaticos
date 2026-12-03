# Atualizar ao desligar: chamado pelo desligar-noite quando o PC esta livre, mesmo antes de desligar.
# FASE 1 = ENSAIO: so procura e LISTA o que instalaria; nao instala nada, nao reinicia.
# Modo lido de "atualizar_modo.txt" ao lado deste script: "ensaio" (omissao) | "desligado". Nao ha modo "real"
# de proposito: ve primeiro os ensaios de varias noites e so depois decides se queres instalar sozinho.
# Regras do que instalaria:
#  - Windows Update: so software de qualidade/seguranca (AutoSelectOnWebSites); fora: controladores, firmware e
#    versoes novas do Windows (categoria Upgrades).
#  - winget: so os Ids da lista "winget-permitidos.txt" ao lado deste script (copia o .exemplo); o resto fica para ti.
#  - Salvaguardas: nao_atualizar.txt (so essa noite), C: com 20 GB livres, antes das 02:15, sem instalacao a meio.
# Escreve atualizar_ultimo.json e devolve uma linha de resumo. Uso: atualizar_ao_desligar.ps1 [-LimiteMin 12]
# Ficheiro so com ASCII: o PowerShell 5.1 le os .ps1 sem BOM como ANSI.
param([int]$LimiteMin = 12)
$ErrorActionPreference = 'Continue'
$aqui = Split-Path -Parent $MyInvocation.MyCommand.Path
$fModo = Join-Path $aqui 'atualizar_modo.txt'
$modo = if (Test-Path $fModo) { ((Get-Content $fModo -Raw) -replace '\s', '').ToLower() } else { 'ensaio' }
if ($modo -notin 'ensaio', 'desligado') { $modo = 'ensaio' }   # qualquer outra coisa (incluindo "real") = ensaio
$saida = Join-Path $aqui 'atualizar_ultimo.json'
$r = [ordered]@{ quando = (Get-Date).ToUniversalTime().ToString('o'); pc = $env:COMPUTERNAME; modo = $modo; saltou = ''
                 wu_instalaria = @(); wu_fora = @(); wu_erro = ''; winget_instalaria = @(); winget_dono = @(); winget_erro = '' }

function Fim($resumo) {
    $r.resumo = $resumo
    [IO.File]::WriteAllText($saida, ($r | ConvertTo-Json -Depth 3 -Compress), (New-Object Text.UTF8Encoding $false))
    return $resumo
}

if ($modo -eq 'desligado') { return (Fim 'atualizar ao desligar: desligado (atualizar_modo.txt)') }

# --- salvaguardas (em ensaio so se registam; em real impediriam a instalacao) ---
$avisos = @()
if (Test-Path (Join-Path $aqui 'nao_atualizar.txt')) { $avisos += 'existe nao_atualizar.txt' }
$livreGb = [int]((Get-PSDrive C).Free / 1GB)
if ($livreGb -lt 20) { $avisos += "C: so com $livreGb GB livres" }
$hm = (Get-Date).Hour * 60 + (Get-Date).Minute
if ($hm -ge 135 -and $hm -lt 480) { $avisos += 'depois das 02:15 (de noite ja nao comeca)' }   # 02:15-08:00
if (Get-Process msiexec, TrustedInstaller -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'msiexec' }) { $avisos += 'instalacao a meio (msiexec)' }
$r.saltou = $avisos -join '; '

# --- Windows Update: so procurar (funciona sem administrador), num processo a parte com limite de tempo ---
$wu = Start-Job -ScriptBlock {
    $s = New-Object -ComObject Microsoft.Update.Session
    $res = $s.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0")
    foreach ($u in $res.Updates) {
        $cats = @($u.Categories | ForEach-Object { $_.Name }) -join ','
        $tipo = if ($u.Type -eq 2) { 'controlador' } elseif ($cats -match 'Upgrade') { 'versao nova' } else { 'software' }
        [pscustomobject]@{ t = $u.Title; tipo = $tipo; auto = [bool]$u.AutoSelectOnWebSites; reinicio = [bool]$u.RebootRequired }
    }
}
if (Wait-Job $wu -Timeout ($LimiteMin * 60 * 2 / 3)) {
    try {
        foreach ($u in @(Receive-Job $wu -ErrorAction Stop)) {
            $t = ($u.t.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '' -replace '[^\x20-\x7e]', '?')
            if ($t.Length -gt 120) { $t = $t.Substring(0, 120) }
            if ($u.tipo -eq 'software' -and $u.auto) { $r.wu_instalaria += $t } else { $r.wu_fora += "$t [$($u.tipo)$(if (-not $u.auto) { ', opcional' })]" }
        }
    } catch { $r.wu_erro = "procura falhou: $($_.Exception.Message)" }
} else { $r.wu_erro = 'procura passou do tempo'; Stop-Job $wu }
Remove-Job $wu -Force -ErrorAction SilentlyContinue

# --- winget: lista do que tem versao nova (sem --include-unknown) cruzada com a lista de permitidos ---
$fPerm = Join-Path $aqui 'winget-permitidos.txt'
$perm = if (Test-Path $fPerm) { @(Get-Content $fPerm | ForEach-Object { ($_ -replace '#.*$', '').Trim() } | Where-Object { $_ }) } else { @() }
$wg = Get-Command winget -ErrorAction SilentlyContinue
if ($wg) {
    $j = Start-Job -ScriptBlock { param($exe) [Console]::OutputEncoding = [Text.Encoding]::UTF8; & $exe upgrade --disable-interactivity --accept-source-agreements 2>&1 | Out-String } -ArgumentList $wg.Source
    if (Wait-Job $j -Timeout ($LimiteMin * 60 / 3)) {
        $txt = Receive-Job $j
        # linhas da tabela: "Nome  Id  Versao  Disponivel  Origem"; o Id e a palavra com um ponto antes da 1.a versao
        foreach ($l in ($txt -split "`r?`n")) {
            if ($l -notmatch '\swinget\s*$') { continue }
            $ids = @([regex]::Matches($l, '(?<=\s)[A-Za-z0-9][A-Za-z0-9\-_]*\.[A-Za-z0-9\.\-_+]+(?=\s)') | ForEach-Object { $_.Value } | Where-Object { $_ -notmatch '^\d' })
            if (-not $ids) { continue }
            $id = $ids[0]
            if ($perm -contains $id) { $r.winget_instalaria += $id } else { $r.winget_dono += $id }
        }
    } else { $r.winget_erro = 'winget passou do tempo'; Stop-Job $j }
    Remove-Job $j -Force -ErrorAction SilentlyContinue
} else { $r.winget_erro = 'winget nao existe' }

$resumo = "atualizar ao desligar [ENSAIO, nada instalado]: Windows Update instalaria $($r.wu_instalaria.Count)" +
          " (fora: $($r.wu_fora.Count)); winget instalaria $($r.winget_instalaria.Count) (para o dono: $($r.winget_dono.Count))" +
          $(if ($r.saltou) { "; salvaguardas: $($r.saltou)" }) + $(if ($r.wu_erro) { "; $($r.wu_erro)" }) + $(if ($r.winget_erro) { "; $($r.winget_erro)" })
return (Fim $resumo)
