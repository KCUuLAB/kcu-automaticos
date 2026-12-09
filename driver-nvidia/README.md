# Driver NVIDIA

Atualiza sozinho o driver **NVIDIA Game Ready (WHQL)** quando o PC está parado. Corre às 04:00 e 15 minutos depois de cada arranque, como SYSTEM, só depois de 30 minutos sem uso. **Nunca reinicia o PC.**

Só instala quando:

- há uma versão Game Ready WHQL mais nova do que a instalada (sem betas nem hotfixes), já com os `dias_espera` da config cumpridos;
- não existe o `pausa.txt` na pasta de dados;
- a placa gráfica está parada (5 leituras do `nvidia-smi`, todas abaixo de `gpu_max_pct`);
- não há nenhum jogo aberto (um `.exe` dentro das `pastas_jogos` ou das bibliotecas do Steam) nem um programa da lista `processos_bloqueio` (por exemplo o OBS);
- há espaço livre e o **Restauro do Sistema está ligado**: antes de instalar cria um ponto de restauro, e sem ele não instala.

O instalador só vem do serviço de drivers da NVIDIA (`gfwsl.geforce.com`) e de `download.nvidia.com`, por HTTPS. Antes de correr, o script confirma a assinatura digital (tem de ser da **NVIDIA Corporation**) e o tamanho anunciado. Guarda também o instalador da versão que tinhas, para poderes voltar atrás.

Se a versão sair com o PC ocupado, avisa uma vez no Discord e volta a tentar nas corridas seguintes.

## Instalar

1. Põe o repositório numa pasta onde **só administradores escrevem** (por exemplo `C:\kcu-automaticos`): a tarefa corre este script como SYSTEM.
2. Copia `config.exemplo.json` para `config.json` e põe o `psid` (série) e o `pfid` (placa) da tua placa. Encontras os dois no site da NVIDIA:
   - abre `https://www.nvidia.com/Download/API/lookupValueSearch.aspx?TypeID=2&ParentID=1`, procura a série (por exemplo `GeForce RTX 40 Series`) e o `Value` é o `psid`;
   - abre `https://www.nvidia.com/Download/API/lookupValueSearch.aspx?TypeID=3&ParentID=<psid>`, procura a tua placa e o `Value` é o `pfid`.

   Muda também o `osid` se usares o Windows 10 (`57`) e as `pastas_jogos`, se os teus jogos estiverem noutro sítio.
3. Testa e instala, no **PowerShell como administrador**:

   ```powershell
   powershell -ExecutionPolicy Bypass -File driver-nvidia\teste.ps1                  # testa as regras, sem rede
   powershell -ExecutionPolicy Bypass -File driver-nvidia\driver_nvidia.ps1 -Ensaio  # diz o que faria, sem mudar nada
   powershell -ExecutionPolicy Bypass -File driver-nvidia\instalar.ps1
   ```

`-Estado` mostra a versão instalada, as disponíveis, os instaladores guardados e o fim do registo. Os dados ficam em `C:\ProgramData\kcu-driver-nvidia` (ou na `pasta_dados` da config), numa pasta onde só administradores e o SYSTEM escrevem.

Avisos no Discord: a tarefa corre como SYSTEM, por isso guarda o webhook **ao nível da máquina**:

```powershell
[Environment]::SetEnvironmentVariable('KCU_DISCORD_WEBHOOK', 'https://discord.com/api/webhooks/...', 'Machine')
```

## Riscos

- **Mexe nos drivers.** Durante a troca o ecrã apaga uns segundos, e um jogo ou programa que use a placa pode fechar. Por isso só instala com a placa parada.
- **Drivers novos às vezes trazem problemas.** Com `dias_espera` a 0 apanhas a versão no dia em que sai. Põe 3 ou 7 se preferires esperar que outros a testem.
- **Opções sem documentação oficial.** A NVIDIA só documenta o `-s` (instalação silenciosa) e os códigos 0 (ok), 1 (falta reiniciar) e outro (falha). O `-noreboot`, o `-noeula` e o serviço de procura de drivers não estão documentados. Se o serviço mudar, o script não instala nada e avisa ao fim de 3 dias.
- **Instala o pacote completo**, como o instalador normal da NVIDIA, sem instalação limpa: as definições do painel ficam.
- **Falta reiniciar.** Quando o setup pede reinício, o script avisa e espera que reinicies tu. Até lá, partes do driver podem continuar na versão antiga.
- **"PC parado"** é o que o Windows decide na condição da tarefa. A regra da placa parada e dos jogos abertos cobre o uso a sério.

## Desfazer

```powershell
New-Item C:\ProgramData\kcu-driver-nvidia\pausa.txt                                  # pausa (apaga o ficheiro para voltar)
powershell -ExecutionPolicy Bypass -File driver-nvidia\driver_nvidia.ps1 -Reverter   # volta ao instalador anterior guardado
powershell -ExecutionPolicy Bypass -File driver-nvidia\instalar.ps1 -Remover         # tira a tarefa
```

O `-Reverter` instala a versão anterior guardada e marca a atual como recusada: a tarefa só volta a instalar uma versão **mais nova**. Com o PC ocupado só reverte com `-Forcar`. Sem instalador guardado, usa o Gestor de Dispositivos (placa gráfica → Propriedades → Controlador → Reverter controlador) ou o ponto de restauro que o script criou.

O `-Remover` tira só a tarefa. A pasta de dados fica com os instaladores guardados (cerca de 1 GB cada): apaga-a à mão se já não a quiseres.
