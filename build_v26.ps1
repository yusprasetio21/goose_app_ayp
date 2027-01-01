Start-Transcript -Path C:\Users\Admin\build_v26.log -Force
Set-Location C:\Users\Admin\goose_app_ayp
Write-Host "=== BUILD v26 START $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ==="
Write-Host "Commit: $(git log --oneline -1)"
flutter build windows --release 2>&1 | Out-Host
if ($LASTEXITCODE -eq 0) {
  Write-Host "V26_RESULT: BUILD_OK"
} else {
  Write-Host "V26_RESULT: BUILD_FAILED"
}
Write-Host "=== BUILD v26 END $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ==="
Stop-Transcript
