Write-Host 'Hamza AI Phase 4 - local tool check' -ForegroundColor Cyan
foreach ($tool in @('llama-server','whisper-cli','piper')) {
  $found = Get-Command $tool -ErrorAction SilentlyContinue
  if ($found) { Write-Host "$tool : found at $($found.Source)" -ForegroundColor Green }
  else { Write-Host "$tool : NOT FOUND (install locally and add to PATH)" -ForegroundColor Yellow }
}
Write-Host "`nModel files in common folders:"
$roots = @("$HOME\AI\Models", "$HOME\AI\HamzaAI\models", "C:\AI\Models", "C:\AI\HamzaAI\models")
foreach ($root in $roots) {
  if (Test-Path $root) {
    Get-ChildItem $root -File -ErrorAction SilentlyContinue |
      Where-Object { $_.Extension -in '.gguf','.bin','.onnx' } |
      Select-Object FullName, @{Name='SizeMB';Expression={[math]::Round($_.Length/1MB,1)}}
  }
}
