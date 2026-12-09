# Corre UMA vez como ADMINISTRADOR. Cria a tarefa "\KCU\Driver NVIDIA": as 04:00 e 15 min depois de cada arranque,
# como SYSTEM, so com o PC parado ha 30 min. Antes: copia config.exemplo.json para config.json e poe o psid e o pfid.
#   powershell -ExecutionPolicy Bypass -File instalar.ps1            instala
#   powershell -ExecutionPolicy Bypass -File instalar.ps1 -Remover   remove a tarefa (os dados e os instaladores ficam)
# Testar sem mudar nada:  powershell -File driver_nvidia.ps1 -Ensaio
param([switch]$Remover)
. (Join-Path $PSScriptRoot '..\comum\tarefa.ps1')
if (-not (Test-Admin)) { 'Corre isto como administrador.'; exit 1 }
if ($Remover) { Remover-Tarefa 'Driver NVIDIA'; "Os dados ficam em $env:ProgramData\kcu-driver-nvidia (ou na pasta_dados da config): apaga-os a mao se quiseres."; exit 0 }
if (-not (Test-Path (Join-Path $PSScriptRoot 'config.json'))) { 'Falta config.json: copia o config.exemplo.json e poe o psid e o pfid da tua placa (ver o README).'; exit 1 }

# pasta de dados: os instaladores correm como SYSTEM, por isso so administradores e SYSTEM escrevem la
$cfg = Get-Content (Join-Path $PSScriptRoot 'config.json') -Raw | ConvertFrom-Json
$dados = if ($cfg.pasta_dados) { $cfg.pasta_dados } else { Join-Path $env:ProgramData 'kcu-driver-nvidia' }
New-Item -ItemType Directory -Force $dados | Out-Null
icacls $dados /inheritance:r /grant:r '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null

$acao = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}"' -f (Join-Path $PSScriptRoot 'driver_nvidia.ps1'))
$boot = New-ScheduledTaskTrigger -AtStartup; $boot.Delay = 'PT15M'
$gatilhos = @((New-ScheduledTaskTrigger -Daily -At '04:00'), $boot)
$def = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit (New-TimeSpan -Hours 3) -RunOnlyIfIdle -IdleDuration (New-TimeSpan -Minutes 30) -IdleWaitTimeout (New-TimeSpan -Hours 2)
$quem = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
Register-ScheduledTask -TaskName 'Driver NVIDIA' -TaskPath '\KCU\' -Action $acao -Trigger $gatilhos -Settings $def -Principal $quem -Force `
    -Description 'Atualiza o driver NVIDIA Game Ready WHQL quando o PC esta parado. Nunca reinicia. Pausa: pausa.txt na pasta de dados.' | Out-Null
"Tarefa 'Driver NVIDIA' criada. Proxima corrida: " + (Get-ScheduledTaskInfo -TaskPath '\KCU\' -TaskName 'Driver NVIDIA').NextRunTime
"Dados, registo e instaladores guardados: $dados"
