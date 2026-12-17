Write-Host '=== Hamza AI Hardware Check ===' -ForegroundColor Cyan
Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model,
  @{Name='RAM_GB';Expression={[math]::Round($_.TotalPhysicalMemory / 1GB, 1)}}
Get-CimInstance Win32_VideoController | Select-Object Name,
  @{Name='AdapterRAM_GB';Expression={if ($_.AdapterRAM) {[math]::Round($_.AdapterRAM / 1GB, 1)} else {'Unknown'}}}
Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" | Select-Object DeviceID,
  @{Name='Free_GB';Expression={[math]::Round($_.FreeSpace / 1GB, 1)}},
  @{Name='Size_GB';Expression={[math]::Round($_.Size / 1GB, 1)}}
Write-Host "`nQwen/model files under common folders:" -ForegroundColor Cyan
$roots = @("$env:USERPROFILE\Downloads", "$env:USERPROFILE\Desktop", "C:\AI\Models")
foreach ($root in $roots) {
  if (Test-Path $root) {
    Get-ChildItem $root -File -Recurse -ErrorAction SilentlyContinue |
      Where-Object { $_.Name -match 'qwen|\.gguf$|\.safetensors$' } |
      Select-Object FullName, @{Name='Size_GB';Expression={[math]::Round($_.Length / 1GB, 2)}}
  }
}
