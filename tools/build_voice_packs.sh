#!/usr/bin/env bash
# Builds the offline voice packs the app downloads (Settings > Read aloud):
#   kokoro-en-fp32-v1.zip   Kokoro-82M v1.0 (hexgrad, Apache 2.0), natural English voices (US and UK)
#   piper-en-john-v1.zip    Piper John (LibriVox public-domain recordings; MIT), light English voice for slow phones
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

# English, light and fast: Piper "John", for slow phones. Earlier light voices
# were fine-tuned from the Lessac voice (research-only recordings) or, for
# LJSpeech, unclear on single words. John is LibriVox recordings (public domain),
# fine-tuned from Kristin, which was trained from scratch on LibriVox; model MIT.
# Pinned to one Hugging Face revision and checked by hash; Piper's own format is
# turned into sherpa-onnx's (metadata in the model, tokens.txt).
hf=https://huggingface.co/rhasspy/piper-voices/resolve/7e394cbe8861b97c4b4bccbae60f2ce57dcd916f/en/en_US/john/medium
mkdir piper-en-john-v1
curl -sSfL -o john.onnx "$hf/en_US-john-medium.onnx"
curl -sSfL -o john.onnx.json "$hf/en_US-john-medium.onnx.json"
curl -sSfL -o piper-en-john-v1/MODEL_CARD "$hf/MODEL_CARD"
echo "789c6c875726e627ddee93d51d8727859abe9c091c3d141591f4b83c2072e988  john.onnx" | sha256sum -c -
grep -q "License: public domain" piper-en-john-v1/MODEL_CARD && grep -q "Finetuned from Kristin" piper-en-john-v1/MODEL_CARD \
  || { echo "unexpected model card for john"; exit 1; }
python3 - <<'PY'
import json, onnx
j = json.load(open('john.onnx.json'))
with open('piper-en-john-v1/tokens.txt', 'w') as t:
    for s, ids in j['phoneme_id_map'].items():
        t.write(f'{s} {ids[0]}\n')
m = onnx.load('john.onnx')
meta = {'model_type': 'vits', 'comment': 'piper', 'language': j['language']['name_english'],
        'voice': j['espeak']['voice'], 'has_espeak': '1', 'n_speakers': str(j['num_speakers']),
        'sample_rate': str(j['audio']['sample_rate'])}
del m.metadata_props[:]
for k, v in meta.items():
    p = m.metadata_props.add(); p.key = k; p.value = v
onnx.save(m, 'piper-en-john-v1/model.onnx')
PY
slim_espeak $k/espeak-ng-data piper-en-john-v1/espeak-ng-data
zip -qr -9 "$out/piper-en-john-v1.zip" piper-en-john-v1

# Turkish, natural: EMA Lightning, exported to ONNX and checked against the original.
python "$repo/tools/ema_export.py" ema-tr-v1
cat > ema-tr-v1/NOTICE <<'TXT'
EMA Lightning by Canberk (https://github.com/canberk7/ema-lightning,
https://huggingface.co/canberkkkkkk/ema-lightning), Apache License 2.0 for the code
and the weights. Converted to ONNX for VocaBloom; the model itself is unchanged.
TXT
zip -qr -9 "$out/ema-tr-v1.zip" ema-tr-v1


ls -la "$out"
