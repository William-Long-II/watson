# Watson script: `b64` turns the words into Base64, and Base64 back
# into text.
#
# Words: any text. Runs with Windows PowerShell, or pwsh elsewhere.
$words = $env:WATSON_QUERY
if (-not $words) { exit 0 }

$items = @()
$encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($words))
$items += @{
  title    = $encoded
  subtitle = 'In Base64: Enter copies it'
  actions  = @(@{ type = 'copy_clipboard'; content = $encoded })
}
try {
  # Strict decoding: bytes that are not text fail into the catch, so
  # ordinary words such as `test` give no junk row.
  $strict = [Text.UTF8Encoding]::new($false, $true)
  $decoded = $strict.GetString([Convert]::FromBase64String($words.Trim()))
  # Watson refuses a blank title, and with it the whole list.
  if (-not $decoded.Trim()) { throw 'blank' }
  $items += @{
    title    = $decoded
    subtitle = 'From Base64: Enter copies it'
    actions  = @(@{ type = 'copy_clipboard'; content = $decoded })
  }
} catch {
  # Not Base64: there is only the one way.
}
[Console]::OutputEncoding = [Text.Encoding]::UTF8
@{ version = 2; items = $items } | ConvertTo-Json -Depth 5 -Compress
