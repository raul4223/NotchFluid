# NotchFluid

![NotchFluid abrindo no notch do MacBook com o Relógio: monta 15 min com os atalhos e inicia o timer](docs/notchfluid.gif)

Um app para o notch do MacBook: o notch vira uma gota de vidro líquido que se abre com a passagem do mouse e mostra música tocando, notas, timer, espelho (câmera), bandeja de arquivos/AirDrop, calendário e o andamento de agentes de código (Claude Code, Codex, Antigravity, OpenCode).

![NotchFluid aberto, nas configurações padrão](docs/notchfluid.png)

## Visual

O vidro segue o Liquid Glass do macOS: transparente, com a luz se curvando na borda da gota, e a superfície ondula de leve como líquido. Em **Ajustes → Aparência** dá para mudar:

- **Vidro:** transparente ou fosco (desfoca o que está atrás e deixa o conteúdo mais legível).
- **Fundo:** de cor sólida a totalmente transparente.
- **Cor:** seis paletas (Oceano, Grafite, Aurora, Ametista, Rosa, Brasa) ou qualquer cor.
- **Arredondamento** das bordas e **fluidez** do líquido.

## Relógio

Timer e cronômetro no estilo do app Relógio da Apple, ocupando o notch inteiro. No timer, role o trackpad ou o mouse sobre as horas, os minutos ou os segundos para ajustar aquela casa (59 s + 1 s vira 1 min); os botões ±1 min e ±1 s e os atalhos de 5, 10, 30 min e 1 h ajudam no resto. A direção da rolagem pode ser invertida em **Ajustes → Relógio**.

As imagens acima estão nas configurações padrão.

Requer **macOS 26** num Mac com notch.

## Instalar

1. Baixe o `NotchFluid.zip` da [última versão](https://github.com/raul4223/NotchFluid/releases/latest) e descompacte.
2. Arraste o `NotchFluid.app` para a pasta **Aplicativos**.
3. O app não é assinado com uma conta de desenvolvedor da Apple, então o macOS bloqueia a primeira abertura. Rode uma vez no Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/NotchFluid.app
   ```

   e abra o app normalmente. (Alternativa: Ajustes do Sistema → Privacidade e Segurança → Abrir Mesmo Assim.)

## Atualizações

O app verifica novas versões no GitHub a cada 6 horas e instala sozinho quando o notch está fechado. Em **Ajustes → Atualizações** dá para verificar na hora ou desligar a instalação automática.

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
