#!/usr/bin/env bash
# Builds the offline voice packs the app downloads (Settings > Read aloud):
#   kokoro-en-fp32-v1.zip   Kokoro-82M v1.0 (hexgrad, Apache 2.0), natural English voices (US and UK)
#   piper-en-ljspeech-v1.zip  Piper LJSpeech (public-domain recordings, trained from scratch; MIT), light English voice for slow phones
#   ema-tr-v1.zip           EMA Lightning (canberk7, Apache 2.0), natural Turkish voice, as ONNX
# Sources: sherpa-onnx "tts-models" release; EMA from Hugging Face via tools/ema_export.py
# (needs Python with torch, ema-lightning, onnx, onnxruntime). Usage: tools/build_voice_packs.sh <out_dir>
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
out=$(realpath -m "${1:-voice-packs}")
mkdir -p "$out"
work=$(mktemp -d)
cd "$work"
src=https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models

# eSpeak NG data with only the English and Turkish dictionaries (Piper uses it to
# turn text into sounds). sherpa-onnx loads eSpeak once per process from the first
# model's folder, so every pack carries both.
slim_espeak() { # <from> <to>
  mkdir -p "$2"
  for f in phondata phonindex phontab intonations lang voices en_dict tr_dict; do cp -r "$1/$f" "$2/"; done
}

# English, natural: Kokoro-82M v1.0 in full precision (int8 slurred words in tests).
curl -sSfL "$src/kokoro-multi-lang-v1_0.tar.bz2" | tar xj
k=kokoro-multi-lang-v1_0
mkdir kokoro-en-fp32-v1
cp $k/model.onnx $k/voices.bin $k/tokens.txt $k/lexicon-us-en.txt $k/lexicon-gb-en.txt $k/LICENSE kokoro-en-fp32-v1/
slim_espeak $k/espeak-ng-data kokoro-en-fp32-v1/espeak-ng-data
printf 'Kokoro-82M v1.0 by hexgrad, Apache 2.0 (https://huggingface.co/hexgrad/Kokoro-82M).\n' > kokoro-en-fp32-v1/NOTICE
zip -qr -9 "$out/kokoro-en-fp32-v1.zip" kokoro-en-fp32-v1

# English, light and fast: Piper LJSpeech, for slow phones. The LibriTTS-R voice
# used before was fine-tuned from the Lessac voice (research-only recordings);
# this one is trained from scratch on LJ Speech (public domain).
curl -sSfL "$src/vits-piper-en_US-ljspeech-medium.tar.bz2" | tar xj
t=vits-piper-en_US-ljspeech-medium
grep -q "License: public domain" $t/MODEL_CARD && grep -q "Trained from scratch" $t/MODEL_CARD \
  || { echo "unexpected model card for ljspeech"; exit 1; }
mkdir piper-en-ljspeech-v1
cp $t/en_US-ljspeech-medium.onnx piper-en-ljspeech-v1/model.onnx
cp $t/tokens.txt $t/MODEL_CARD piper-en-ljspeech-v1/
slim_espeak $t/espeak-ng-data piper-en-ljspeech-v1/espeak-ng-data
zip -qr -9 "$out/piper-en-ljspeech-v1.zip" piper-en-ljspeech-v1

# Turkish, natural: EMA Lightning, exported to ONNX and checked against the original.
python "$repo/tools/ema_export.py" ema-tr-v1
cat > ema-tr-v1/NOTICE <<'TXT'
EMA Lightning by Canberk (https://github.com/canberk7/ema-lightning,
https://huggingface.co/canberkkkkkk/ema-lightning), Apache License 2.0 for the code
and the weights. Converted to ONNX for VocaBloom; the model itself is unchanged.
TXT
zip -qr -9 "$out/ema-tr-v1.zip" ema-tr-v1


ls -la "$out"
