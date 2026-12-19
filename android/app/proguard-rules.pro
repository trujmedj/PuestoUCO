# Reglas de R8 para la versión release.
#
# El lector QR (mobile_scanner) usa ML Kit, y ML Kit crea sus componentes por
# reflexión a partir de los nombres que hay en el manifiesto. R8 elimina sus
# constructores sin argumentos porque nadie los llama desde el código, y en
# release el escáner fallaba siempre con «Could not instantiate
# ...ComponentRegistrar» y un NullPointerException al abrir la cámara.
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
-keep class com.google.mlkit.common.internal.MlKitComponentDiscoveryService { *; }
