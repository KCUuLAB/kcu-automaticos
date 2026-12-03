# Atualizar ao desligar

Antes de o [`desligar-noite`](../desligar-noite) desligar o PC, vê o que há para atualizar e escreve o que **instalaria**.
Por agora é **só ensaio**: não instala nada nem reinicia. A ideia é veres várias noites de ensaio antes de confiares nele.

## O que instalaria

- **Windows Update:** só atualizações de qualidade e de segurança. Ficam de fora os controladores, o firmware e as versões novas do Windows.
- **winget:** só os programas da tua lista `winget-permitidos.txt` (copia o `winget-permitidos.exemplo.txt`). O resto fica para ti.

## Salvaguardas

Não avança se existir `nao_atualizar.txt` ao lado do script (vale só essa noite), se o C: tiver menos de 20 GB livres, se já passar das 02:15 ou se houver uma instalação a meio.

## Usar

Não precisa de tarefa própria: o `desligar-noite` chama-o sozinho se esta pasta existir ao lado. Para testar à mão:

```powershell
powershell -ExecutionPolicy Bypass -File atualizar-ao-desligar\atualizar_ao_desligar.ps1
```

Escreve o resultado em `atualizar_ultimo.json` e devolve uma linha de resumo. Para o desligar, escreve `desligado` num ficheiro `atualizar_modo.txt` ao lado do script.
Se houver alguma coisa para instalar, o desligar noturno avisa no Discord (se o tiveres ligado).
