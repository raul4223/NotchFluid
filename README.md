# NotchFluid

![NotchFluid aberto no notch do MacBook](docs/notchfluid.png)

Um app para o notch do MacBook: o notch vira uma bolha de líquido escura que se abre com a passagem do mouse e mostra música tocando, notas, timer, espelho (câmera), bandeja de arquivos/AirDrop, calendário e o andamento de agentes de código (Claude Code, Codex, Antigravity, OpenCode).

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

Depois de uma atualização o macOS pode pedir de novo as permissões (câmera, calendário, áudio), porque o app é assinado ad-hoc.

## Compilar

```bash
./install.sh          # compila e instala em /Applications
```

Para publicar uma versão nova (precisa do `gh` logado):

```bash
./release.sh 1.2 "O que mudou"
```
