# Самоподпись тестовой сборки Windows

Для своих тестовых сборок Black Day можно подписать исполняемые файлы через
Windows Authenticode. Самоподпись не подтверждает издателя для других ПК и не
убирает предупреждения SmartScreen. Не добавляйте сертификат в доверенные корни
и не используйте эти сборки как публичный канал автообновлений.

## Один раз: создать локальный сертификат

В PowerShell под учётной записью, которая собирает игру:

```powershell
$cert = New-SelfSignedCertificate -Type CodeSigningCert `
  -Subject 'CN=Black Day Developer Build' `
  -FriendlyName 'Black Day self-signed development code' `
  -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 `
  -KeyExportPolicy NonExportable -CertStoreLocation 'Cert:\CurrentUser\My' `
  -NotAfter (Get-Date).AddYears(2)
$cert.Thumbprint
```

Сохраните отпечаток. Закрытый ключ остаётся в личном хранилище Windows.
Не помещайте ключ, PFX или пароль от него в проект, чат или журнал.
Не создавайте новый сертификат для каждой сборки.

## Подписать и упаковать

На Windows распакуйте чистую сборку в отдельный каталог, затем:

```powershell
.\tools\release\sign_windows_local.ps1 -PackageDirectory .\stage -Thumbprint $cert.Thumbprint
.\tools\release\sign_windows_local.ps1 -PackageDirectory .\stage -Thumbprint $cert.Thumbprint -VerifyOnly
```

Подписываются BlackDay.exe, релизный нативный DLL и BlackDayUpdater.exe,
если последний есть. Скрипт не заменяет чужую подпись. Целостность и отпечаток
проверяются, статус недоверенного корня допустим только для ожидаемой самоподписи.
После подписи запускайте дымовой тест и пересчитывайте SHA-256; хеши неподписанного
архива больше не подходят. Если есть манифест пакета, сначала пересоберите его.

Эта процедура не подписывает манифест автообновлений и не меняет доверие Windows.
Для автоматического обновления с проверкой издателя нужна отдельная политика
доверия, например подпись манифеста с закреплённым публичным ключом.
