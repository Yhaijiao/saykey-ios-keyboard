#!/usr/bin/env bash
# Install SayKey on the AWS GPU instance from files pushed by push-from-pc.ps1.
# Run once: sudo bash ~/saykey-upload/app/cloud/aws/setup_gpu.sh
# Audio and transcripts are never written to disk; only a last-activity time is.
set -euo pipefail
if [[ "$EUID" -ne 0 ]]; then echo 'Run with sudo.' >&2; exit 2; fi
UPLOAD=${SAYKEY_UPLOAD:-/home/ubuntu/saykey-upload}
BASE=/srv/capswriter
LIB_URL=https://github.com/Yhaijiao/saykey-releases/releases/download/aws-gpu-libs/llama-b10621-cuda12.6-sm75.tar.gz
LIB_SHA256=${SAYKEY_LIB_SHA256:-5d06dcac1af617c9435e8fd61abdddcfefaf434ee7d81b4216aade0495a55fd2}

nvidia-smi -L || { echo 'No NVIDIA driver yet: wait for first-boot setup and reboot to finish (see /var/log/saykey-bootstrap.log).' >&2; exit 2; }
for f in "$UPLOAD/app/cloud/install.sh" "$UPLOAD/private-export.tar.gz" \
         "$UPLOAD/models/qwen3_asr_llm.gguf" "$UPLOAD/models/qwen3_asr_encoder_frontend.onnx" \
         "$UPLOAD/models/qwen3_asr_encoder_backend.onnx"; do
  [[ -f "$f" ]] || { echo "Missing upload: $f" >&2; exit 2; }
done

echo '== 1/6 app code and private runtime'
install -d -m 0755 "$BASE" "$BASE/app"
rm -rf "$BASE/app/bridge" "$BASE/app/cloud"
cp -r "$UPLOAD/app/bridge" "$UPLOAD/app/cloud" "$BASE/app/"
chown -R root:root "$BASE/app"
# scp from Windows creates 0700 folders; the capswriter service user must read the code.
chmod -R a+rX "$BASE/app"
install -d -m 0700 "$BASE/private"
if [[ ! -f "$BASE/private/desktop/private-manifest.json" ]]; then
  python3 -B "$BASE/app/cloud/unpack_private.py" --archive "$UPLOAD/private-export.tar.gz" --destination "$BASE/private/desktop"
fi
MODEL_DIR="$BASE/private/desktop/models/Qwen3-ASR/Qwen3-ASR-1.7B"
install -d -m 0700 "$MODEL_DIR"
for f in "$UPLOAD"/models/*; do mv -f "$f" "$MODEL_DIR/"; done
STREAM=''
if [[ -d "$UPLOAD/stream-model" ]]; then
  rm -rf "$BASE/private/stream-model"; mv "$UPLOAD/stream-model" "$BASE/private/stream-model"
fi
[[ -d "$BASE/private/stream-model" ]] && STREAM="$BASE/private/stream-model"

echo '== 2/6 idle auto-stop (30 min without recognition -> power off; disk is kept)'
install -m 0644 "$BASE/app/cloud/capswriter-idle-stop.service" "$BASE/app/cloud/capswriter-idle-stop.timer" /etc/systemd/system/
chmod 0755 "$BASE/app/cloud/idle_stop.sh"
systemctl daemon-reload
systemctl enable --now capswriter-idle-stop.timer

echo '== 3/6 GPU libraries'
# libggml-cuda links libnccl.so.2, which the CUDA build archive does not bundle.
DEBIAN_FRONTEND=noninteractive apt-get install -y -q libnccl2
install -d -m 0700 "$BASE/private/state"
ARCHIVE="$BASE/private/state/llama-cuda.tar.gz"
curl -fsSL -o "$ARCHIVE" "$LIB_URL"
echo "$LIB_SHA256  $ARCHIVE" | sha256sum -c -

echo '== 4/6 service settings (GPU on, live preview if present)'
install -d /etc/systemd/system/capswriter-asr.service.d /etc/systemd/system/capswriter-gateway.service.d
# Every llama binding directory install_native.py fills, so libggml-cuda finds cudart/cublas.
LIBS=$(find "$BASE/private/desktop/core/server/engines" -name llama.py -printf '%h/bin\n' | sort -u | paste -sd:)
cat > /etc/systemd/system/capswriter-asr.service.d/gpu.conf <<UNIT
[Service]
Environment=CAPSWRITER_GPU=1
Environment=LD_LIBRARY_PATH=$LIBS
UNIT
GATEWAY_ARGS="--private-root $BASE/private/desktop --token-file $BASE/private/bridge-token.txt --hotwords-state $BASE/private/hotword-backups --enable-hotword-save --activity-file $BASE/private/state/last-activity"
[[ -n "$STREAM" ]] && GATEWAY_ARGS="$GATEWAY_ARGS --stream-model $STREAM"
cat > /etc/systemd/system/capswriter-gateway.service.d/aws.conf <<UNIT
[Service]
ExecStart=
ExecStart=$BASE/venv-bridge/bin/python -B $BASE/app/cloud/gateway.py $GATEWAY_ARGS
MemoryMax=3G
UNIT

echo '== 5/6 dependencies, model check and speech probe (about 10 minutes)'
export LD_LIBRARY_PATH=$LIBS
CAPSWRITER_NATIVE_ARCHIVE="$ARCHIVE" CAPSWRITER_NATIVE_SHA256="$LIB_SHA256" bash "$BASE/app/cloud/install.sh"
# Live preview (边说边上屏) needs sherpa-onnx in the gateway environment.
[[ -n "$STREAM" ]] && "$BASE/venv-bridge/bin/pip" install -q -r "$BASE/app/bridge/requirements-stream.txt"
systemctl restart capswriter-asr.service capswriter-gateway.service

echo '== 6/6 Tailscale HTTPS address'
# Public HTTPS like the home computer (Tailscale Funnel); every request still needs the pairing token.
tailscale funnel --bg 8765
NAME=$(tailscale status --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')
nvidia-smi --query-gpu=name,memory.used --format=csv,noheader
echo
echo "Done. In SayKey Lab choose 'AWS 云端' and enter:"
echo "  地址:   https://$NAME"
echo "  配对码: $(cat "$BASE/private/bridge-token.txt")"
