# Testa as funcoes puras do driver_nvidia.ps1 sem rede nem administrador:  powershell -File teste.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'driver_nvidia.ps1')
$falhas = 0
function Confere($Nome, $Ok) { if ($Ok) { "ok    $Nome" } else { "FALHA $Nome"; $script:falhas++ } }
function Item($V, $Url, $Nome = 'GeForce Game Ready Driver', $Beta = '0', $Data = 'Tue Nov 3, 2026') {
  [pscustomobject]@{ downloadInfo = [pscustomobject]@{ Version = $V; ReleaseDateTime = $Data; DownloadURL = $Url; Name = [uri]::EscapeDataString($Nome)
    IsWHQL = '1'; IsBeta = $Beta; DetailsURL = ''; DownloadURLFileSize = '1.04 GB' } }
}
$u = 'https://us.download.nvidia.com/Windows/{0}/{0}-desktop-win10-win11-64bit-international-dch-whql.exe'
$resp = [pscustomobject]@{ Success = '3'; IDS = @((Item '621.40' ($u -f '621.40')), (Item '621.10' ($u -f '621.10')), (Item '622.00' ($u -f '622.00') -Beta '1')) }
$l = @(ConvertFrom-NvLookup $resp)
Confere 'le a lista' ($l.Count -eq 3 -and $l[0].Bytes -eq 1.04e9)
Confere 'escolhe a mais nova WHQL sem beta' ((Select-NvVersao $l ([version]'621.10')).Texto -eq '621.40')
Confere 'nada a fazer se ja esta na mais nova' ($null -eq (Select-NvVersao $l ([version]'621.40')))
Confere 'respeita as recusadas' ($null -eq (Select-NvVersao $l ([version]'621.10') 0 @('621.40')))
Confere 'respeita os dias de espera' ($null -eq (Select-NvVersao $l ([version]'621.10') 7 @() ([datetime]'2026-11-05')))
$mau = { param($url) try { ConvertFrom-NvLookup ([pscustomobject]@{ Success = '1'; IDS = @(Item '621.40' $url) }) | Out-Null; $false } catch { $true } }
Confere 'recusa outro servidor' (& $mau 'https://exemplo.com/621.40-driver.exe')
Confere 'recusa http' (& $mau 'http://us.download.nvidia.com/621.40-driver.exe')
Confere 'recusa nome de outra versao' (& $mau 'https://us.download.nvidia.com/Windows/621.40/600.00-driver.exe')
Confere 'recusa resposta vazia' $(try { ConvertFrom-NvLookup ([pscustomobject]@{ Success = '0' }) | Out-Null; $false } catch { $true })
Confere 'formata 2 casas' ((Format-NvVersao ([version]'621.1')) -eq '621.01')
Confere 'codigos do setup' ((Get-NvResultadoSetup 0) -eq 'ok' -and (Get-NvResultadoSetup 1) -eq 'reiniciar' -and (Get-NvResultadoSetup 5) -eq 'falha')
Confere 'assinatura so da NVIDIA Corporation' ((Test-NvAssinatura ([pscustomobject]@{ Status = 'Valid'; SignerCertificate = @{ Subject = 'CN=NVIDIA Corporation, O=NVIDIA Corporation, L=Santa Clara' } })) -and
  -not (Test-NvAssinatura ([pscustomobject]@{ Status = 'Valid'; SignerCertificate = @{ Subject = 'CN=X, O=NVIDIA Corporation Fake' } })) -and
  -not (Test-NvAssinatura ([pscustomobject]@{ Status = 'HashMismatch'; SignerCertificate = @{ Subject = 'O=NVIDIA Corporation' } })))
$fs = @('C:\i\600.10-a.exe', 'C:\i\610.20-a.exe', 'C:\i\621.40-a.exe', 'C:\i\590.00-a.exe')
Confere 'guarda os mantidos e os mais novos' ((@(Select-NvGuardar $fs @('C:\i\590.00-a.exe') 2) -join ',') -eq 'C:\i\610.20-a.exe,C:\i\600.10-a.exe')
Confere 'reverter para o anterior mais alto' ((Select-NvReverter $fs ([version]'621.40')) -eq 'C:\i\610.20-a.exe')
Confere 'reverter sem anterior' ($null -eq (Select-NvReverter $fs ([version]'590.00')))
$p = @([pscustomobject]@{ Name = 'jogo.exe'; Path = 'C:\Jogos\X\jogo.exe' }, [pscustomobject]@{ Name = 'launcher.exe'; Path = 'C:\Jogos\Launcher\launcher.exe' }, [pscustomobject]@{ Name = 'outro.exe'; Path = 'C:\JogosX\outro.exe' })
Confere 'jogos abertos com excecoes' ((@(Get-NvJogosAbertos $p @('C:\Jogos') @('\Launcher\')) -join ',') -eq 'jogo.exe')
$cfgT = [pscustomobject]@{ gpu_amostras = 3; gpu_max_pct = 10; livre_min_gb = 3 }
Confere 'livre quando tudo calmo' (@(Get-NvBloqueios ([pscustomobject]@{ GpuAmostras = @(1, 2, 0); LivreGB = 50; PrecisaGB = 2; RestauroAtivo = $true }) $cfgT).Count -eq 0)
Confere 'bloqueia com GPU ocupada, pausa, pouco espaco e sem restauro' (@(Get-NvBloqueios ([pscustomobject]@{ Pausa = $true; GpuAmostras = @(1, 40, 0); LivreGB = 4; PrecisaGB = 2; RestauroAtivo = $false }) $cfgT).Count -eq 4)
if ($falhas) { "$falhas falha(s)"; exit 1 } else { 'tudo ok' }
