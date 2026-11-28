#!/usr/bin/env bash
# Gera as pastas de plataforma do Flutter e aplica as permissões necessárias.
# Rodar uma vez, na raiz do projeto:  bash setup.sh
# No Windows funciona no Git Bash; ou use setup.ps1 no PowerShell.
set -euo pipefail

flutter create --org com.ensaio --project-name ensaio \
  --platforms android,ios,windows,linux,macos .
rm -f test/widget_test.dart
flutter pub get

# Android: internet, microfone e HTTP sem TLS (servidor de desenvolvimento e proxy local do just_audio)
MANIFEST=android/app/src/main/AndroidManifest.xml
if ! grep -q 'android.permission.INTERNET' "$MANIFEST"; then
  sed -i.bak 's|<application|<uses-permission android:name="android.permission.INTERNET"/> <application|' "$MANIFEST"
fi
if ! grep -q 'android.permission.RECORD_AUDIO' "$MANIFEST"; then
  sed -i.bak 's|<application|<uses-permission android:name="android.permission.RECORD_AUDIO"/> <application|' "$MANIFEST"
fi
if ! grep -q 'usesCleartextTraffic' "$MANIFEST"; then
  sed -i.bak 's|<application|<application android:usesCleartextTraffic="true"|' "$MANIFEST"
fi
rm -f "$MANIFEST.bak"

# Android: o plugin de gravação precisa de minSdk 23
for G in android/app/build.gradle android/app/build.gradle.kts; do
  [ -f "$G" ] || continue
  sed -i.bak -E 's/minSdk(Version)? *=? *flutter\.minSdkVersion/minSdk = 23/' "$G"
  rm -f "$G.bak"
done

# macOS e iOS só compilam num Mac, então usamos o PlistBuddy de lá
PB=/usr/libexec/PlistBuddy
MIC="O Ensaio usa o microfone para gravar voz e instrumentos por cima das músicas."
if [ -x "$PB" ]; then
  # macOS: o sandbox bloqueia rede, leitura de arquivos e microfone por padrão
  for ENT in macos/Runner/DebugProfile.entitlements macos/Runner/Release.entitlements; do
    "$PB" -c "Add :com.apple.security.network.client bool true" "$ENT" 2>/dev/null || true
    "$PB" -c "Add :com.apple.security.files.user-selected.read-only bool true" "$ENT" 2>/dev/null || true
    "$PB" -c "Add :com.apple.security.device.audio-input bool true" "$ENT" 2>/dev/null || true
  done
  "$PB" -c "Add :NSMicrophoneUsageDescription string $MIC" macos/Runner/Info.plist 2>/dev/null || true
  # iOS: microfone e HTTP durante o desenvolvimento
  "$PB" -c "Add :NSMicrophoneUsageDescription string $MIC" ios/Runner/Info.plist 2>/dev/null || true
  "$PB" -c "Add :NSAppTransportSecurity dict" ios/Runner/Info.plist 2>/dev/null || true
  "$PB" -c "Add :NSAppTransportSecurity:NSAllowsArbitraryLoads bool true" ios/Runner/Info.plist 2>/dev/null || true
fi

echo
echo "Pronto. Exemplos:"
echo "  flutter run -d windows --dart-define=API_URL=http://localhost:8000"
echo "  flutter run -d linux   --dart-define=API_URL=http://localhost:8000"
echo "  flutter run -d android --dart-define=API_URL=http://SEU_IP:8000"
