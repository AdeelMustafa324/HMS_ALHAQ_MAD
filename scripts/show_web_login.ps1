# The synthetic staging vault can only be read by its provisioning Windows account.
param(
    [ValidateSet('admin','receptionist','doctor','nurse','head_nurse','lab','billing','verifier','relief')]
    [string]$Role='admin',
    [switch]$VerifyOnly
)
$ErrorActionPreference='Stop'
$path=Join-Path $env:LOCALAPPDATA 'AlHaqHMS\wcqupnyrowjovqabocrr\staging.dpapi'
if (!(Test-Path -LiteralPath $path)) {throw 'Synthetic logins are unavailable on this Windows account.'}
$sealed=ConvertTo-SecureString ([IO.File]::ReadAllText($path))
$accounts=[System.Net.NetworkCredential]::new('', $sealed).Password | ConvertFrom-Json
$roles=[ordered]@{admin='Administrator';receptionist='Receptionist';doctor='Doctor';nurse='Nurse';head_nurse='Head nurse';lab='Laboratory';billing='Billing';verifier='Second laboratory verifier';relief='Relief nurse'}
$primary=@($roles.Keys)
foreach($item in $accounts.PSObject.Properties) {
    if (!$roles.Contains($item.Name) -and $item.Value.full_name) {
        $roles[$item.Name]="$($item.Value.full_name)  ($($item.Value.username))"
    }
}
foreach($name in $roles.Keys) {
    $entry=$accounts.$name
    $roleName=if ($name -eq 'verifier') {'lab'} elseif ($name -eq 'relief') {'nurse'} else {$name}
    $named=$entry.username -cmatch '^hms\.(admin|receptionist|head_nurse|doctor|lab|billing|nurse)\.([a-z][a-z0-9_-]*)$' -and
        (($name -in $primary -and $Matches[1] -eq $roleName) -or ($name -notin $primary -and $Matches[2] -eq $name))
    if (!$entry -or $entry.pending -or (!$named -and $entry.username -ne "hms.$name") -or !$entry.password) {throw "Account unavailable for $name."}
}
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$form=[System.Windows.Forms.Form]::new()
$form.Text='Al-Haq HMS   |   Web test logins'
$form.ClientSize=[Drawing.Size]::new(450,306)
$form.Font=[Drawing.Font]::new('Segoe UI',10)
$form.FormBorderStyle='FixedDialog'
$form.StartPosition='CenterScreen'
$form.MaximizeBox=$false
function Add-HmsLoginControl([string]$Type,[string]$Text,[int]$X,[int]$Y,[int]$Width,[int]$Height) {
    $control=New-Object "System.Windows.Forms.$Type"
    $control.Text=$Text
    $control.SetBounds($X,$Y,$Width,$Height)
    $form.Controls.Add($control)
    return $control
}
[void](Add-HmsLoginControl Label 'Choose a synthetic staff account' 24 19 400 25)
$selector=Add-HmsLoginControl ComboBox '' 24 48 400 31
$selector.DropDownStyle='DropDownList'
[void]$selector.Items.AddRange([object[]]$roles.Values)
[void](Add-HmsLoginControl Label 'Username' 24 94 96 28)
$userBox=Add-HmsLoginControl TextBox '' 124 90 300 27
$userBox.ReadOnly=$true
[void](Add-HmsLoginControl Label 'Password' 24 139 96 28)
$passBox=Add-HmsLoginControl TextBox '' 124 135 300 27
$passBox.ReadOnly=$true
$passBox.UseSystemPasswordChar=$true
$reveal=Add-HmsLoginControl CheckBox 'Show password' 124 173 190 27
$reveal.Add_CheckedChanged({$passBox.UseSystemPasswordChar=!$reveal.Checked})
[void](Add-HmsLoginControl Label 'Use only for the synthetic workspace on this computer. Keep credentials out of screenshots and messages.' 24 208 400 46)
$close=Add-HmsLoginControl Button 'Close' 316 260 108 32
$close.Add_Click({$form.Close()})
$form.CancelButton=$close
$selector.Add_SelectedIndexChanged({
    $reveal.Checked=$false
    $selected=(@($roles.Keys))[$selector.SelectedIndex]
    $userBox.Text=$accounts.$selected.username
    $passBox.Text=$accounts.$selected.password
})
try {
    if($VerifyOnly) {
        foreach($name in $roles.Keys){
            $selector.SelectedItem=$roles[$name]
            if ($userBox.Text -ne $accounts.$name.username -or $passBox.Text -cne $accounts.$name.password -or !$passBox.UseSystemPasswordChar) {throw 'Account selector validation failed.'}
        }
        Write-Output "PASS all $($roles.Count) account selections with passwords masked"
    } else {
        $selector.SelectedItem=$roles[$Role]
        [void]$form.ShowDialog()
    }
} finally {
    $passBox.Clear()
    $form.Dispose()
}
