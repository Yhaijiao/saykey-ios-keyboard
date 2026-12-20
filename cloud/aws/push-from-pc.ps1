# Push SayKey's recognition files from the home PC to the AWS GPU server over
# Tailscale, then run the one-time setup there. Nothing goes through GitHub or
# any public address. Usage (PowerShell, from the repository folder):
#   .\cloud\aws\push-from-pc.ps1
param(
  [string]$Desktop = 'C:\Users\YaoHa\Desktop\CapsWriter-Offline',
  [string]$StreamModel = '',
  [string]$Server = 'ubuntu@saykey-aws'
)
$ErrorActionPreference = 'Stop'
$repo = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$models = Join-Path $Desktop 'models\Qwen3-ASR\Qwen3-ASR-1.7B'
if (-not (Test-Path (Join-Path $models 'qwen3_asr_llm.gguf'))) { throw "Models not found under $models (use -Desktop)" }
if (-not $StreamModel) {
  foreach ($c in @((Join-Path $repo 'private\stream-model'),
                   'C:\Users\YaoHa\CodexShare\CapsWriter-iOS-ZeroFee-20261105\branches\phone-asr\private\stream-model',
                   'C:\Users\YaoHa\CodexShare\CapsWriter-iOS-ZeroFee-20261105\private\stream-model')) {
    if (Test-Path $c) { $StreamModel = $c; break }
  }
}

Write-Host '== 1/4 Export the private runtime (no credentials, no models)'
$work = Join-Path $env:TEMP 'saykey-aws'
if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory $work | Out-Null
$export = Join-Path $work 'private-export.tar.gz'
python (Join-Path $repo 'cloud\export_private.py') --desktop $Desktop --output $export
if ($LASTEXITCODE) { throw 'export failed' }

Write-Host "== 2/4 Copy app code to $Server (Tailscale SSH may open a browser once to confirm)"
ssh -o StrictHostKeyChecking=accept-new $Server 'rm -rf ~/saykey-upload && mkdir -p ~/saykey-upload/app ~/saykey-upload/models'
if ($LASTEXITCODE) { throw "cannot reach $Server over Tailscale" }
scp -r (Join-Path $repo 'bridge') (Join-Path $repo 'cloud') "${Server}:saykey-upload/app/"
scp $export "${Server}:saykey-upload/"

Write-Host '== 3/4 Copy models (a few GB; depends on home upload speed)'
foreach ($m in 'qwen3_asr_encoder_frontend.onnx', 'qwen3_asr_encoder_backend.onnx', 'qwen3_asr_llm.gguf') {
  scp (Join-Path $models $m) "${Server}:saykey-upload/models/"
  if ($LASTEXITCODE) { throw "copy failed: $m" }
}
if ($StreamModel) { scp -r $StreamModel "${Server}:saykey-upload/stream-model" } else { Write-Host 'No live-preview model found; skipping (final text still works).' }

Write-Host '== 4/4 Install on the server (about 10 minutes)'
ssh -t $Server 'sudo bash ~/saykey-upload/app/cloud/aws/setup_gpu.sh'
Remove-Item -Recurse -Force $work
