# Aracê para Mac

Seu dia num widget: passos, minutos ativos, calorias, sono, bateria do celular e do relógio Samsung e, se quiser, as contas do mês.

![Widget do Aracê com dados de exemplo](docs/widget.png)

*Aracê* vem do tupi e é traduzido como aurora, o nascer do dia.

Este é o app da barra de menus e o widget. Os dados vêm do [app do celular](https://github.com/juannBrandao/arace-android), direto pela rede Wi-Fi, sem servidor no meio.

## Requisitos

- macOS 14 ou mais novo. Testado só em Mac com chip Apple.
- Ferramentas de linha de comando da Apple: `xcode-select --install`.
- Um celular Samsung com o app do Aracê. Testado só com Galaxy S24 Ultra e Galaxy Watch Ultra 2, em português.

## Instalar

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

## Testes

- `Arace.app/Contents/MacOS/Pilha --snapshot <pasta>` confere as regras dos dados e desenha as telas em PNG.
- `Arace.app/Contents/MacOS/Pilha --test-finance <url>` faz login e consulta em um servidor falso.
