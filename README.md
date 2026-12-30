<p align="center"><img src="docs/icone.png" width="128" alt="Ícone do NotchFluid: uma gota azul sorrindo, escorrendo do notch"></p>
<h1 align="center">NotchFluid</h1>
<p align="center">O notch do seu MacBook vira uma gota de vidro líquido com música, calendário, arquivos e seus agentes de IA.<br>Tudo fica no seu Mac.</p>
<p align="center"><a href="https://github.com/raul4223/NotchFluid/releases/latest"><b>Baixar a última versão</b></a> · macOS 26 · MacBook com notch · português e inglês · grátis</p>

![NotchFluid aberto com música, agenda do dia e dois agentes trabalhando](docs/notchfluid.png)

## Responda seus agentes direto do notch

![O Claude faz uma pergunta e as opções aparecem no notch](docs/agentes.png)

O notch avisa quando um agente está trabalhando e quando termina. A partir daí você não precisa voltar para o app nem para o terminal:

- **Perguntas:** quando o Claude Code pede para você escolher, as opções aparecem no notch. Clique em uma ou escreva outra resposta. Com o app do agente na frente, a pergunta fica nele, a não ser que você ligue o contrário em **Ajustes → Agentes**.
- **Responder:** passe o mouse na sessão e clique em Responder. Se o agente ainda estiver trabalhando, a mensagem fica guardada até ele terminar.
- **Permissões (opcional):** veja o comando e escolha Permitir ou Negar.

| | Avisa quando termina | Responder | Perguntas | Permissões |
|---|:---:|:---:|:---:|:---:|
| Claude Code (terminal e app) | ✓ | ✓ | ✓ | ✓ |
| Codex | ✓ | ✓ ¹ | no app | ✓ ² |
| Antigravity, OpenCode | ✓ | copia o texto e abre o app | no app | no app |

¹ Usa a fila oficial do Codex: a conversa aberta recebe na hora; se estiver fechada, recebe quando você abrir.
² O Codex pede uma confirmação única: digite `/hooks` no terminal dele.

Isso vem desligado. Ao ligar em **Ajustes → Agentes**, o app acrescenta uma entrada na configuração do agente e guarda uma cópia do arquivo; ao desligar, retira.

## O que mais ele faz

- **Música:** capa, letra sincronizada, escolha da saída de som e player em tela cheia, com capas animadas do Apple Music quando o álbum tem uma. Mostra o selo Dolby Atmos ou Lossless quando o app Música informa o formato.
- **Letra que acompanha a música (beta):** quando a música não tem letra, ou tem uma sem tempo, o app ouve o player uma vez, no próprio Mac, e monta a letra completa na ordem cantada para a próxima vez. O que não estava na letra original aparece em itálico, como foi ouvido. Dá para corrigir verso a verso ou colar a letra completa, e o app só acha os tempos. A letra pronta vale em qualquer player, no app ou no navegador; vídeos comuns do YouTube ficam de fora. Vem desligado; ligue em **Ajustes → Música**. O som não é gravado nem enviado.
- **Lista de reprodução:** as próximas músicas do Apple Music, do Spotify, do YouTube e do YouTube Music (no Chrome, Safari e similares). No Spotify e no YouTube, a lista precisa ser pública.
- **Spotify Connect (opcional):** toque no Echo, na TV ou no celular e veja a fila na ordem certa, mesmo no aleatório. Exige conta Premium e um Client ID seu, criado no painel do Spotify; o passo a passo está em **Ajustes → Música**.
- **Calendário:** agenda, semana ou mês, com lembretes e criação de eventos.
- **Avisos:** volume, brilho, bateria do Mac e dos acessórios (com o seu modelo de AirPods em 3D) e downloads concluídos.
- **Mensagens (beta):** leia e responda iMessage, WhatsApp e outros pelo notch. O texto entra no botão "Responder" do próprio aviso do macOS e quem envia é o app de mensagens; não há API não oficial nem automação do WhatsApp. Se o aviso já sumiu, o texto é copiado e o app se abre.
- **Arquivos:** solte no notch para guardar ou mandar por AirDrop, com prévia, compactar e converter imagens.
- **Tela bloqueada:** música e timers à vista.
- **Widgets:** monte o Recanto na galeria com notas, espelho, timer, sistema, baterias e mais.
- **Barra de menus livre:** com música ou agente ativo, passe o mouse nas laterais do notch e ele recolhe para você clicar no ícone que estava atrás.

![Calendário em semana](docs/calendario.png)

### Relógio

Timer e cronômetro no estilo do app da Apple. Role o trackpad sobre horas, minutos ou segundos para ajustar.

![Timer de 15 minutos montado com os atalhos](docs/notchfluid.gif)

### Vidro

Escolha entre **dinâmico**, **transparente** e **fosco**, e ajuste profundidade, suavidade, cor, arredondamento e fluidez em **Ajustes → Aparência**.

## Privacidade

Não há conta, servidor nosso, telemetria nem anúncios. Notas, arquivos, calendário, mensagens e o que você escreve para os agentes não passam por nós: a conversa com o agente acontece por um canal local do seu Mac.

O app só usa a internet para:

| O quê | O que é enviado | Dá para desligar |
|---|---|:---:|
| Atualizações (GitHub) | nada além do pedido da versão mais nova | ✓ |
| Letras (LRCLIB) | título, artista, álbum e duração da música | ✓ |
| Mais do artista (Spotify e iTunes) | no Spotify, os endereços da faixa e do artista; nos outros, o nome do artista (e a busca da música no YouTube, se você tocar por ele) | ✓ (vem desligado) |
| Lista de reprodução (Spotify e YouTube) | o endereço da lista, do vídeo e das faixas, sem login nem cookies | ✓ (vem desligado) |
| Spotify Connect | o que a API oficial do Spotify pede para ler aparelhos e fila; o acesso fica nas Chaves do Mac | ✓ (só se você conectar) |
| Capas animadas (Apple Music) | título, artista e álbum da música | ✓ (vem desligado) |

As permissões do macOS (calendário, câmera, áudio, Acessibilidade) só são pedidas quando você usa o recurso, e o código está todo aqui para conferir.

## Instalar

1. Baixe o **`NotchFluid.dmg`** da [última versão](https://github.com/raul4223/NotchFluid/releases/latest) e abra.
2. Arraste o NotchFluid para a pasta **Aplicativos**.
3. Tente abrir o app. Como ele não é assinado com uma conta paga de desenvolvedor da Apple, o macOS bloqueia a primeira abertura: vá em **Ajustes do Sistema › Privacidade e Segurança** e clique em **Abrir Mesmo Assim**. É só na primeira vez.

   Se preferir o Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/NotchFluid.app
   ```

O `NotchFluid.zip` da mesma página é usado pela atualização automática.

## Idiomas

Português e inglês, seguindo o idioma do Mac (os outros idiomas usam o inglês). Para escolher só para o NotchFluid: Ajustes do Sistema › Geral › Idioma e Região › Aplicativos.

As traduções ficam em `Resources/<idioma>.lproj`; `python3 scripts/check-strings.py` mostra o que falta traduzir.

## Atualizações

O app verifica novas versões no GitHub a cada 6 horas e instala sozinho quando o notch está fechado. Em **Ajustes → Geral** dá para verificar na hora ou desligar a instalação automática.

A partir da versão 1.5 o app é assinado sempre com o mesmo certificado, então o macOS mantém as permissões (câmera, calendário, áudio) entre as atualizações. Ao passar para a 1.5 elas são pedidas uma última vez.

## Compilar

```bash
./install.sh          # compila e instala em /Applications
./make-dmg.sh         # gera o DMG a partir de build/NotchFluid.app
```

O `build.sh` assina com o certificado "NotchFluid Self Signed" do Keychain quando ele existe (senão, assinatura ad-hoc). Quem compila o próprio app pode criar um certificado de assinatura de código com esse nome no Acesso às Chaves.

Para publicar uma versão nova (precisa do `gh` logado):

```bash
./release.sh 1.2 "O que mudou"
```

## Licença

O código é aberto sob a [Apache 2.0](LICENSE): pode usar, modificar e distribuir, inclusive comercialmente. Ao distribuir o NotchFluid ou algo baseado nele, mantenha os avisos de direitos autorais e o crédito que está no arquivo [`NOTICE`](NOTICE).

Ficam fora da licença:

- o nome NotchFluid, o ícone do app e o desenho do mascote (`Resources/AppIcon`, `docs/icone.png` e `Sources/NotchFluid/Design/Mascot.swift`), que são reservados ao autor. Versões modificadas devem usar nome, ícone e mascote próprios;
- os logos e as marcas de terceiros (como os de `Resources/agents`), que pertencem aos seus donos.

*The code is licensed under Apache 2.0; keep the copyright notices and the credit in `NOTICE` when you redistribute it. The NotchFluid name, app icon and mascot artwork are reserved, and third-party logos belong to their owners.*

---

<sub>\* O NotchFluid é um projeto independente e não tem parceria, patrocínio nem vínculo com nenhuma marca. Os agentes, apps, aparelhos e logos que aparecem no app e nas imagens servem somente para demonstrar e identificar as funcionalidades. Todas as marcas pertencem aos seus respectivos donos.</sub>

<sub>\* NotchFluid is an independent project and is not affiliated with, sponsored by or endorsed by any brand. The agents, apps, devices and logos shown in the app and images are there only to demonstrate and identify its features. All trademarks belong to their respective owners.</sub>
