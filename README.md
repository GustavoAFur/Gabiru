# Gabiru

<p align="center">
  <img src="assets/icon.png" alt="Ícone do Gabiru" width="240">
</p>

Estúdio de transmissão ao vivo para macOS, feito em SwiftUI. Captura tela, câmera e microfone, compõe cenas com camadas e transmite por RTMP/RTMPS para YouTube, Twitch, Kick ou qualquer servidor compatível.

## Recursos

- **Captura de tela**: escolha uma tela inteira (qualquer monitor) ou uma janela aberta numa lista dentro do app. O áudio do sistema é capturado junto e misturado ao microfone.
- **Câmera e microfone**: escolha dos dispositivos, medidor de nível, volume, mudo e seleção de microfone.
- **Camadas**: tela, câmera, página web, texto, imagem e grupos.
  - Mover e redimensionar no canvas (Shift mantém a proporção), opacidade, cantos arredondados, ocultar, reordenar e arrastar para dentro de grupos.
  - **Grupos**: selecione o grupo na lista para mover e redimensionar todas as camadas juntas pelo canvas.
  - **Texto**: conteúdo com até 4 linhas, tamanho, cor e negrito.
  - **Imagem**: arquivo copiado para a pasta do app, com encaixe "Ajustar" ou "Preencher".
  - **Web**: renderiza uma URL com fundo transparente, útil para widgets de chat e de Pix (Streamlabs, LivePix e outros). Tem modo interativo para fazer login numa janela e modos de fundo: original, transparente, remover branco ou remover preto.
- **Cenas**: várias cenas com árvores de camadas próprias, lista vertical com rolagem e nomes editáveis. Só a cena ativa captura tela e áudio.
- **Transmissão**: RTMP/RTMPS em H.264 High (1080p a 6 Mbps ou 720p a 4 Mbps, 30 fps) e AAC 128 kbps a 48 kHz. Destinos com URL, chave e qualidade próprias: YouTube, Twitch, Kick e Outro.
- **Ao vivo**: ponto vermelho, cronômetro, botão Encerrar, estado de conexão, aviso de erro e detecção de queda do servidor.
- **Persistência**: cenas, camadas, imagens, preferências e chaves ficam salvas localmente.

## Requisitos

- macOS 14 ou mais recente
- Xcode 26 ou mais recente (o HaishinKit 2.3 exige as ferramentas do Xcode 26)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) para gerar o projeto: `brew install xcodegen`

## Como compilar e rodar

```sh
./build.sh
```

O script gera o projeto com XcodeGen, compila em Debug, reaplica a assinatura local e abre o `Gabiru.app`.

Também dá para abrir o projeto no Xcode:

```sh
xcodegen generate
open Gabiru.xcodeproj
```

O `build.sh` assina o bundle em modo ad-hoc com um requisito designado fixo (`identifier "com.gustavo.gabiru"`). O macOS amarra permissões de tela, câmera e microfone a essa identidade, então builds feitos pelo script mantêm as permissões. Se você compilar direto pelo Xcode, a assinatura muda a cada build e as permissões precisam ser concedidas de novo.

## Versionamento

A versão segue SemVer (`MAJOR.MINOR.PATCH`) e fica em `project.yml`. Para alterar:

```sh
./bump-version.sh patch   # correções
./bump-version.sh minor   # novos recursos compatíveis
./bump-version.sh major   # mudanças incompatíveis
./bump-version.sh set 1.2.3
```

O `make-dmg.sh` incrementa o número de build (`CFBundleVersion`/`CURRENT_PROJECT_VERSION`) a cada DMG gerado e usa a versão no nome do arquivo.

## Permissões

Na primeira vez, o macOS pede:

- **Gravação do Áudio do Sistema e da Tela**: em Ajustes do Sistema › Privacidade e Segurança. Depois de ativar o Gabiru, use o botão "Reiniciar o Gabiru" que aparece no seletor de tela para a permissão valer.
- **Câmera** e **Microfone**: aceite os avisos ou ative em Ajustes do Sistema › Privacidade e Segurança.

Se negar câmera ou microfone, o app abre normalmente e mostra o aviso no inspetor e na faixa de microfone.

## Como usar

1. Adicione camadas pelos botões do painel esquerdo: Tela, Câmera, Web, Texto, Imagem ou Grupo.
2. Ajuste posição, tamanho, opacidade e cantos no inspetor ou arraste direto no canvas.
3. Crie cenas pelo "+" na seção Cenas.
4. Clique na engrenagem, escolha o destino, cole a chave da transmissão e salve.
5. Clique em "Transmitir". O ponto fica vermelho e o cronômetro começa a contar.

O ícone de nota musical na faixa inferior abre o volume e o mudo do áudio do sistema.

## Onde os dados ficam salvos

Tudo fica na sua máquina, em `~/Library/Application Support/Gabiru`:

- `workspace.json`: cenas, camadas, posição, tamanho, URLs dos widgets e seleção de áudio.
- `images/`: imagens importadas para as camadas de imagem.
- `stream-key-youtube`, `stream-key-twitch`, `stream-key-kick`, `stream-key-custom`: chaves de transmissão por destino, com permissão 0600.

URLs, qualidade, destino selecionado, câmera e microfone ficam em `UserDefaults`. As chaves são gravadas em arquivos locais protegidos por permissão de usuário, não no Keychain.

## Estrutura do projeto

```
Gabiru/
  Gabiru/
    GabiruApp.swift        ponto de entrada e AppDelegate
    Studio.swift           estado da cena, camadas, cenas, persistência e transmissão
    Models/                Layer, StudioScene, WorkspaceStore, ImageStore, LegacyMigration
    Capture/               ScreenCaptureKit, câmera, microfone, navegador e buffers
    Compositor/            composição Core Image, preview Metal e renderização de texto
    Streaming/             RTMP/RTMPS (HaishinKit), mixer de áudio, credenciais
    UI/                    painéis, canvas, inspetor, seletor de tela e ajustes
  project.yml              definição do projeto para o XcodeGen
  build.sh                 compila, assina com requisito estável e abre o app
```

## Limitações conhecidas

- Camadas de tela precisam ter o conteúdo escolhido de novo depois de reabrir o app; o filtro do ScreenCaptureKit não pode ser serializado.
- Camadas Web atualizam por snapshots a 10 fps.
- O áudio do sistema entra nas capturas de tela inteira. Em capturas de janela isolada, depende do que o macOS entrega para aquela janela.
- O áudio dos widgets toca no Mac e pode entrar no stream quando a captura é da tela inteira. Se o microfone captar os alto-falantes, pode haver eco.
- Apenas H.264 a 30 fps, em 1080p ou 720p, e uma transmissão por vez.
- O app não é notarizado. Um DMG distribuído fora do seu Mac vai disparar o aviso do Gatekeeper; para distribuir sem aviso é preciso assinar com Developer ID e notarizar.

## Licença

MIT. Veja [LICENSE](LICENSE).

Dependências de terceiros: HaishinKit e Logboard, ambos BSD 3-Clause. Veja [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

YouTube, Twitch, Kick, Streamlabs e LivePix são marcas de seus respectivos donos. Este projeto não tem vínculo com nenhum deles.
