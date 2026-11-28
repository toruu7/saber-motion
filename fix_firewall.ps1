Get-NetFirewallRule | Where-Object { $_.DisplayName -like "*godot_v4.7.2*" -and $_.Action -eq "Block" } | Remove-NetFirewallRule
if (-not (Get-NetFirewallRule -DisplayName "Saber Motion UDP" -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -DisplayName "Saber Motion UDP" -Direction Inbound -Protocol UDP -LocalPort 47810,47811 -Action Allow -Profile Any | Out-Null
}
Write-Host "Firewall fixed! Inbound UDP 47810 & 47811 are now ALLOWED." -ForegroundColor Green
Get-NetFirewallRule | Where-Object { $_.DisplayName -match "Godot|Saber" } | Format-Table DisplayName, Direction, Action, Profile -AutoSize
pause
