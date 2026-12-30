Start-Transcript -Path C:\Users\Admin\build_v25.log -Force
Set-Location C:\Users\Admin\goose_app_ayp
Write-Host "=== BUILD v25 START $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ==="
Write-Host "Commit: $(git log --oneline -1)"
flutter build apk --debug 2>&1 | Out-Host
if ($LASTEXITCODE -eq 0) {
  Write-Host "V25_RESULT: BUILD_OK"
  Copy-Item build\app\outputs\flutter-apk\app-debug.apk C:\Users\Admin\goose-aye-v25.apk -Force
  Write-Host "APK copied to C:\Users\Admin\goose-aye-v25.apk"
} else {
  Write-Host "V25_RESULT: BUILD_FAILED"
}
Write-Host "=== BUILD v25 END $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ==="
Stop-Transcript
