# PuestoUCO - preparación del proyecto Android (ejecutar una vez en la carpeta del proyecto)
#   powershell -ExecutionPolicy Bypass -File setup.ps1
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

Write-Host "1/4 Generando la carpeta android/ con flutter create..." -ForegroundColor Cyan
flutter create . --org es.uco --project-name puesto_uco --platforms android
if ($LASTEXITCODE -ne 0) { throw "flutter create ha fallado. Revisa 'flutter doctor'." }

# flutter create añade un test de ejemplo que no aplica a esta app
if (Test-Path "test/widget_test.dart") { Remove-Item "test/widget_test.dart" }

function Escribir($ruta, $texto) {
  # UTF-8 sin BOM (Gradle y aapt lo prefieren)
  [System.IO.File]::WriteAllText((Resolve-Path $ruta), $texto, (New-Object System.Text.UTF8Encoding $false))
}

Write-Host "2/4 Permisos de NFC y cámara, y App Links de las etiquetas..." -ForegroundColor Cyan
$manifest = "android/app/src/main/AndroidManifest.xml"
$xml = Get-Content $manifest -Raw
if ($xml -notmatch "android.permission.NFC") {
  $permisos = @"

    <uses-permission android:name="android.permission.NFC" />
    <uses-permission android:name="android.permission.CAMERA" />
    <uses-feature android:name="android.hardware.nfc" android:required="false" />
    <uses-feature android:name="android.hardware.camera" android:required="false" />
"@
  $xml = [regex]::Replace($xml, '(<manifest[^>]*>)', "`$1$permisos", 1)
}
if ($xml -notmatch "trujmedj.github.io") {
  $filtros = @"

            <meta-data android:name="flutter_deeplinking_enabled" android:value="true" />
            <!-- Enlaces de GitHub Pages (https://trujmedj.github.io/PuestoUCO/r/?t=<token> y /inv/) abren la app -->
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="https" android:host="trujmedj.github.io" android:pathPrefix="/PuestoUCO/" />
            </intent-filter>
            <!-- Leer la etiqueta con la app cerrada -->
            <intent-filter>
                <action android:name="android.nfc.action.NDEF_DISCOVERED" />
                <category android:name="android.intent.category.DEFAULT" />
                <data android:scheme="https" android:host="trujmedj.github.io" android:pathPrefix="/PuestoUCO/r" />
            </intent-filter>
"@
  $xml = [regex]::Replace($xml, '(\s*</activity>)', "$filtros`$1", 1)
}
$xml = $xml -replace 'android:label="puesto_uco"', 'android:label="PuestoUCO"'
Escribir $manifest $xml

Write-Host "3/4 minSdk 26 (Android 8.0, RNF-09)..." -ForegroundColor Cyan
$gradle = Get-ChildItem "android/app/build.gradle*" | Select-Object -First 1
$g = Get-Content $gradle.FullName -Raw
$g = $g -replace 'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 26'
$g = $g -replace 'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 26'
Escribir $gradle.FullName $g

Write-Host "3b/4 compileSdk 36 para los plugins (nfc_manager compila contra android-31)..." -ForegroundColor Cyan
$raiz = "android/build.gradle.kts"
$r = Get-Content $raiz -Raw
if ($r -notmatch "compileSdk = 36") {
  $bloque = @"
subprojects {
    afterEvaluate {
        if (plugins.hasPlugin("com.android.library")) {
            extensions.configure<com.android.build.api.dsl.LibraryExtension> {
                compileSdk = 36
            }
        }
    }
}

"@
  $r = [regex]::Replace($r, '(subprojects \{\s*project\.evaluationDependsOn)', "$bloque`$1", 1)
  Escribir $raiz $r
}

Write-Host "3c/4 Notificaciones locales: permisos, receivers y desugaring..." -ForegroundColor Cyan
$manifest = "android/app/src/main/AndroidManifest.xml"
$xml = Get-Content $manifest -Raw
if ($xml -notmatch "POST_NOTIFICATIONS") {
  $permNotif = @"

    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
"@
  $xml = [regex]::Replace($xml, '(<manifest[^>]*>)', "`$1$permNotif", 1)
}
if ($xml -notmatch "ScheduledNotificationReceiver") {
  $receivers = @"
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>

"@
  $xml = [regex]::Replace($xml, '(\s*<meta-data\s+android:name="flutterEmbedding")', "`n$receivers`$1", 1)
}
Escribir $manifest $xml
$gradle = Get-ChildItem "android/app/build.gradle*" | Select-Object -First 1
$g = Get-Content $gradle.FullName -Raw
if ($g -notmatch "isCoreLibraryDesugaringEnabled") {
  $g = [regex]::Replace($g, '(compileOptions \{)', "`$1`n        isCoreLibraryDesugaringEnabled = true", 1)
  $g = $g.TrimEnd() + "`n`ndependencies {`n    coreLibraryDesugaring(`"com.android.tools:desugar_jdk_libs:2.1.4`")`n}`n"
}
Escribir $gradle.FullName $g

Write-Host "4/4 Descargando dependencias..." -ForegroundColor Cyan
flutter pub get

Write-Host ""
Write-Host "Listo. Conecta el movil (depuracion USB) o abre un emulador y ejecuta:  flutter run" -ForegroundColor Green
Write-Host "Tests:  flutter test      Analisis:  flutter analyze" -ForegroundColor Green
