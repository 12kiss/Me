#!/bin/bash
# Une application par processeur, tirée de l'application complète : même code, même
# numéro, même signature, sans les bibliothèques des autres téléphones.
set -euo pipefail
out=build/app/outputs/flutter-apk; full=$out/COLOMBE.apk
outils=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
cle=android/key.properties
[ -f "$cle" ] || { echo "Pas de clé permanente : seule l'application complète est publiée."; exit 0; }
lire() { grep "^$1=" "$cle" | cut -d= -f2-; }
export STORE=$(lire storePassword) KEY=$(lire keyPassword)
empreinte() { "$outils/apksigner" verify --print-certs "$1" | grep "certificate SHA-256" | grep -oE '[0-9a-f]{64}' | sort -u; }
code() { "$outils/aapt2" dump badging "$1" | grep -m1 "^package:" | sed "s/.*versionCode='\([0-9]*\)'.*/\1/"; }
echo "Signature de l'application complète : $(empreinte "$full")"
for abi in arm64-v8a armeabi-v7a; do
  rm -f mince.apk fini.apk; cp "$full" mince.apk
  autres=$(unzip -Z1 mince.apk 'lib/*' | grep -v "^lib/$abi/" || true)
  [ -z "$autres" ] || echo "$autres" | zip -q -d mince.apk -@
  unzip -Z1 mince.apk "lib/$abi/libflutter.so" "lib/$abi/libapp.so" >/dev/null
  "$outils/zipalign" -P 16 -f 4 mince.apk fini.apk
  "$outils/apksigner" sign --ks android/app/colombe-upload-keystore.jks --ks-key-alias "$(lire keyAlias)" --ks-pass env:STORE --key-pass env:KEY fini.apk
  echo "Signature $abi : $(empreinte fini.apk)"
  "$outils/apksigner" verify fini.apk
  [ "$(empreinte fini.apk)" = "$(empreinte "$full")" ] || { echo "Signature différente"; exit 1; }
  [ "$(code fini.apk)" = "$(code "$full")" ] || { echo "Numéro différent"; exit 1; }
  mv fini.apk "$out/COLOMBE-$abi.apk"
done
rm -f mince.apk; ls -l "$out"/COLOMBE*.apk
