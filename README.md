# Aracê para Mac

Seu dia num widget: passos, minutos ativos, calorias, sono, bateria do celular e do relógio Samsung e, se quiser, as contas do mês.

![Widget do Aracê com dados de exemplo](docs/widget.png)

*Aracê* vem do tupi e é traduzido como aurora, o nascer do dia.

## Baixar

**[Baixar o Aracê para Mac](https://github.com/juannBrandao/arace-mac/releases/latest/download/Arace.dmg)** e o **[app do celular](https://github.com/juannBrandao/arace-android/releases/latest/download/Arace-celular.apk)**. Os links levam sempre à versão mais nova.

1. Abra o `Arace.dmg` e arraste o Aracê para Aplicativos.
2. Abra o app. O macOS vai avisar que não conhece o desenvolvedor, porque o app não tem a assinatura paga da Apple. Para liberar, vá em **Ajustes do Sistema > Privacidade e Segurança** e clique em **Abrir Mesmo Assim**.
3. No celular, instale o APK, toque em **Conectar ao Mac** e leia o código QR.
4. Clique com o botão direito na mesa, escolha **Editar Widgets** e adicione o Aracê.

Para atualizar, baixe de novo e substitua o app em Aplicativos.

Este é o app da barra de menus e o widget. Os dados vêm do [app do celular](https://github.com/juannBrandao/arace-android), direto pela rede Wi-Fi, sem servidor no meio.

## Requisitos

- macOS 14 ou mais novo, com chip Apple ou Intel. Testado em uso só em Mac com chip Apple.
- Um celular Samsung com o app do Aracê. Testado só com Galaxy S24 Ultra e Galaxy Watch Ultra 2, em português.

## Compilar

Precisa das ferramentas da Apple: `xcode-select --install`.

```bash
./instalar.sh
```

O script compila, põe o `Arace.app` em Aplicativos e abre. Leia o código QR com o app do celular e adicione o widget em **Editar Widgets**.

## Como funciona

- O Mac só escuta (TCP 47621, Bonjour `_pilha._tcp`). O celular envia a cada 15 minutos, mais ou menos.
- As mensagens usam AES-128-GCM com a chave do QR e um contador contra repetição. Formato em `Sources/Pilha/Wire.swift`.
- Tudo fica em `~/Library/Application Support/Pilha`, legível só pelo seu usuário. O widget lê apenas o `life.json`.
- Para mostrar algo novo, acrescente um campo em `Life` e um bloco em `LifeCard` (`Sources/Pilha/Shared`).

O projeto nasceu com o nome Pilha, que continua nos identificadores internos para as instalações antigas seguirem atualizando.

## Finanças (opcional)

Lê o [Minhas Finanças](https://minhasfinancas.app.br) pelo MCP dele. O login é no navegador, com permissão só de leitura (`finances:read`), e o acesso fica no seu Mac. "Ocultar valores", na engrenagem, troca os números por pontos.

Projeto independente, sem vínculo com Samsung, Apple ou Minhas Finanças.

## Publicar uma versão

Com as mudanças em um commit, rode `./lancar.sh "o que mudou"`. Ele testa, sobe a versão, envia ao GitHub e publica o `Arace.dmg`.

## Testes

- `Arace.app/Contents/MacOS/Pilha --snapshot <pasta>` confere as regras dos dados e desenha as telas em PNG.
- `Arace.app/Contents/MacOS/Pilha --test-finance <url>` faz login e consulta em um servidor falso.
