<p align="center"><img src="docs/icone.png" width="128" alt="Ícone do NotchFluid: uma gota azul sorrindo, escorrendo do notch"></p>
<h1 align="center">NotchFluid</h1>
<p align="center">O notch do seu MacBook vira uma gota de vidro líquido com música, calendário, arquivos e seus agentes de IA.<br>Tudo fica no seu Mac.</p>
<p align="center"><a href="https://github.com/raul4223/NotchFluid/releases/latest"><b>Baixar a última versão</b></a> · macOS 26 · MacBook com notch · grátis</p>

![NotchFluid aberto com música, agenda do dia e dois agentes trabalhando](docs/notchfluid.png)

## Responda seus agentes direto do notch

![O Claude faz uma pergunta e as opções aparecem no notch](docs/agentes.png)

O notch avisa quando um agente está trabalhando e quando termina. A partir daí você não precisa voltar para o app nem para o terminal:

- **Perguntas:** quando o Claude Code pede para você escolher, as opções aparecem no notch. Clique em uma ou escreva outra resposta.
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
- **Lista de reprodução:** as próximas músicas do Apple Music, do Spotify, do YouTube e do YouTube Music (no Chrome, Safari e similares). No Spotify e no YouTube, a lista precisa ser pública.
- **Spotify Connect (opcional):** toque no Echo, na TV ou no celular e veja a fila na ordem certa, mesmo no aleatório. Exige conta Premium e um Client ID seu, criado no painel do Spotify; o passo a passo está em **Ajustes → Música**.
- **Calendário:** agenda, semana ou mês, com lembretes e criação de eventos.
- **Avisos:** volume, brilho, bateria do Mac e dos acessórios (com o seu modelo de AirPods em 3D) e downloads concluídos. Mensagens do iMessage e do WhatsApp estão em teste.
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
| Mais do artista (iTunes) | nome do artista | ✓ (vem desligado) |
| Lista de reprodução (Spotify e YouTube) | o endereço da lista, do vídeo e das faixas, sem login nem cookies | ✓ (vem desligado) |
| Spotify Connect | o que a API oficial do Spotify pede para ler aparelhos e fila; o acesso fica nas Chaves do Mac | ✓ (só se você conectar) |
| Capas animadas (Apple Music) | título, artista e álbum da música | ✓ (vem desligado) |

As permissões do macOS (calendário, câmera, áudio, Acessibilidade) só são pedidas quando você usa o recurso, e o código está todo aqui para conferir.

## Instalar

1. Baixe o `NotchFluid.zip` da [última versão](https://github.com/raul4223/NotchFluid/releases/latest) e descompacte.
2. Arraste o `NotchFluid.app` para a pasta **Aplicativos**.
3. O app não é assinado com uma conta de desenvolvedor da Apple, então o macOS bloqueia a primeira abertura. Rode uma vez no Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/NotchFluid.app
   ```

   e abra o app normalmente. (Alternativa: Ajustes do Sistema → Privacidade e Segurança → Abrir Mesmo Assim.)

## Atualizações

O app verifica novas versões no GitHub a cada 6 horas e instala sozinho quando o notch está fechado. Em **Ajustes → Geral** dá para verificar na hora ou desligar a instalação automática.

A partir da versão 1.5 o app é assinado sempre com o mesmo certificado, então o macOS mantém as permissões (câmera, calendário, áudio) entre as atualizações. Ao passar para a 1.5 elas são pedidas uma última vez.

## Compilar

```bash
./install.sh          # compila e instala em /Applications
```

O `build.sh` assina com o certificado "NotchFluid Self Signed" do Keychain quando ele existe (senão, assinatura ad-hoc). Quem compila o próprio app pode criar um certificado de assinatura de código com esse nome no Acesso às Chaves.

Para publicar uma versão nova (precisa do `gh` logado):

```bash
./release.sh 1.2 "O que mudou"
```
