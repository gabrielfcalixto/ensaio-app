# Ensaio

> [English version](README.md)

App de ensaio para banda: toca a música separada em faixas, muda tom e velocidade em tempo real,
mostra os acordes, repete trechos e grava voz e instrumentos por cima. Roda em Android, iOS,
Windows, Linux e macOS.

O backend que separa as faixas fica em [ensaio-api](https://github.com/gabrielfcalixto/ensaio-api).

## Funcionalidades

- Biblioteca com o status do processamento em tempo real
- Player com todas as faixas sincronizadas (voz, bateria, baixo, guitarra, piano, outros)
- Volume, mute (M) e solo (S) por faixa
- Modo ensaio: um toque tira só o seu instrumento para você tocar junto
- Tom de -6 a +6 semitons, com o nome do tom atualizado
- Velocidade de 50% a 150% sem mudar o tom, mostrando o BPM resultante
- Acorde atual em destaque e os próximos três, já transpostos
- Loop A-B
- Áudio hi-fi: FLAC 24 bits / 44,1 kHz sem perda, ou AAC 256 kbps para economizar dados
- Tom em alta qualidade (opcional): o servidor transpõe com Signalsmith em vez do player
- Gravar por cima: voz, guitarra, violão, baixo, teclado ou qualquer instrumento, com contagem
  antes de começar, medidor de nível e escolha da entrada (interface de áudio, microfone USB)
- Gravar com a música mais lenta ou em outro tom: a gravação é convertida para o original
- Gravar ideia: grava do zero, vai para a biblioteca com BPM, tom e acordes detectados
- Desktop: layout em duas colunas e atalhos de teclado

| Plataforma | Player | Tom em tempo real |
|---|---|---|
| Android | ExoPlayer (just_audio) | sim |
| Windows, Linux, macOS | libmpv (just_audio_media_kit) | sim |
| iOS | AVPlayer (just_audio) | não: o servidor devolve as faixas transpostas |

O modo hi-fi (FLAC) ainda não foi testado no iPhone. Se alguma faixa não tocar lá, use o modo
Econômico em Ajustes.

## Gravação

1. Abra uma música e toque no microfone.
2. Escolha o instrumento, se quer a contagem de um compasso, e toque em Gravar.
3. A música toca e a gravação acontece ao mesmo tempo. Com loop marcado, começa no início do loop.
4. Pare, e a gravação aparece no mixer como uma faixa nova, com volume, mute, solo e botão de excluir.

O app grava em WAV sem perda, com ganho automático, cancelamento de eco e supressão de ruído
desligados, para não achatar a dinâmica nem cortar harmônicos do instrumento.

Para gravar bem:
- Use fone com fio. Caixa de som vaza a música na gravação; fone Bluetooth atrasa 150 ms ou mais.
- Ajuste a compensação de latência em Ajustes. Se a gravação ficar atrasada em relação à música,
  aumente o valor. Comece com 0 a 30 ms em interface de áudio no PC, 80 a 200 ms em celular Android
  e 20 a 60 ms em iPhone.
- Guitarra e baixo: ligue numa interface de áudio e escolha ela em Ajustes > Entrada, em mono.

## Atalhos no desktop

| Tecla | Ação |
|---|---|
| Espaço | tocar / pausar |
| Esquerda / Direita | voltar / avançar 5 s |
| Cima / Baixo | subir / descer o tom |
| `[` / `]` | velocidade -5% / +5% |
| L | marcar início e fim do loop |
| Esc | limpar o loop |

Na biblioteca, clique com o botão direito numa música para excluir. No celular, toque longo.

## Rodando

Precisa do Flutter 3.27 ou mais novo.

```bash
bash setup.sh        # uma vez: gera android/, ios/, windows/, linux/, macos/ e aplica permissões
                     # (internet, microfone, minSdk 23 no Android)
```

No Windows, rode o `setup.sh` pelo Git Bash.

```bash
flutter run -d windows --dart-define=API_URL=http://localhost:8000
flutter run -d linux   --dart-define=API_URL=http://localhost:8000
flutter run -d macos   --dart-define=API_URL=http://localhost:8000
flutter run -d android --dart-define=API_URL=http://SEU_IP:8000
```

No emulador Android, o padrão `http://10.0.2.2:8000` já aponta para o seu PC. No celular, use o IP
do PC na rede. O endereço também pode ser trocado dentro do app, no ícone de ajustes.

### Dependências por plataforma

- **Linux:** `sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev mpv pulseaudio-utils ffmpeg`
  (os dois últimos são usados pela gravação)
- **Windows:** Visual Studio 2022 com "Desenvolvimento para desktop com C++"
- **macOS / iOS:** Xcode

### Gerando os instaladores

```bash
flutter build apk --release
flutter build windows --release
flutter build linux --release
flutter build macos --release
```

O GitHub Actions faz isso a cada push na `main`: roda `flutter analyze` e os testes, compila para
Android, Windows, Linux e macOS e deixa os arquivos na aba Actions, em Artifacts.

## Estrutura

```
lib/
  main.dart                 tema e inicialização do áudio no desktop
  api.dart                  cliente HTTP do backend
  models.dart               música, análise, acordes
  settings.dart             endereço do servidor e API key
  audio/stem_mixer.dart     sincronização das faixas, mix, tom, velocidade, loop
  audio/take_recorder.dart  gravação em WAV sem perda
  music/chords.dart         transposição de acordes e nomes das faixas
  screens/                  biblioteca, player, gravar ideia e ajustes
  widgets/recording.dart    configuração da gravação, contagem e medidor de nível
  widgets/responsive.dart   largura máxima para telas grandes
test/
  chords_test.dart
```

As pastas de plataforma (`android/`, `windows/` etc.) são geradas pelo `setup.sh` e ficam fora do git.
Se for customizar ícone, nome ou assinatura, tire-as do `.gitignore` e commite.
