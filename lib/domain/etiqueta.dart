import 'dart:convert';

import '../core/config.dart';

class EtiquetaNoValida implements Exception {
  const EtiquetaNoValida(this.motivo);

  final String motivo;

  @override
  String toString() => 'Etiqueta no válida: $motivo';
}

/// Analiza el contenido leído de una etiqueta NFC o de un QR y devuelve el
/// token del recurso. La etiqueta solo identifica el recurso (RNF-06).
class AnalizadorEtiqueta {
  const AnalizadorEtiqueta({
    this.host = AppConfig.hostEtiquetas,
    this.ruta = AppConfig.rutaEtiquetas,
  });

  final String host;
  final String ruta;

  static final _formatoToken = RegExp(r'^[A-Za-z0-9_-]{6,64}$');

  String token(String? contenido) {
    if (contenido == null || contenido.trim().isEmpty) {
      throw const EtiquetaNoValida('etiqueta vacía');
    }
    final uri = Uri.tryParse(contenido.trim());
    if (uri == null || !uri.hasScheme) {
      throw const EtiquetaNoValida('no es una URL');
    }
    if (uri.scheme != 'https' || uri.host.toLowerCase() != host.toLowerCase()) {
      throw const EtiquetaNoValida('URL de otro sitio');
    }
    final base = ruta.endsWith('/') ? ruta.substring(0, ruta.length - 1) : ruta;
    if (uri.path != base && !uri.path.startsWith('$base/')) {
      throw const EtiquetaNoValida('ruta desconocida');
    }
    final t = uri.queryParameters['t'];
    if (t == null || !_formatoToken.hasMatch(t)) {
      throw const EtiquetaNoValida('token ausente o mal formado');
    }
    return t;
  }

  /// Devuelve null en lugar de lanzar.
  String? intentar(String? contenido) {
    try {
      return token(contenido);
    } on EtiquetaNoValida {
      return null;
    }
  }
}

/// Prefijos abreviados del registro URI de NDEF (NFC Forum RTD URI).
const _prefijosUri = <String>[
  '', 'http://www.', 'https://www.', 'http://', 'https://', 'tel:', 'mailto:',
  'ftp://anonymous:anonymous@', 'ftp://ftp.', 'ftps://', 'sftp://', 'smb://',
  'nfs://', 'ftp://', 'dav://', 'news:', 'telnet://', 'imap:', 'rtsp://',
  'urn:', 'pop:', 'sip:', 'sips:', 'tftp:', 'btspp://', 'btl2cap://',
  'btgoep://', 'tcpobex://', 'irdaobex://', 'file://', 'urn:epc:id:',
  'urn:epc:tag:', 'urn:epc:pat:', 'urn:epc:raw:', 'urn:epc:', 'urn:nfc:',
];

/// Convierte un registro NDEF en texto. Devuelve null si no es URI ni texto.
/// [tnf]: 1 = well-known, 3 = absolute URI.
String? decodificarRegistroNdef(int tnf, List<int> tipo, List<int> payload) {
  try {
    if (tnf == 1 && tipo.length == 1 && tipo[0] == 0x55) {
      // 'U': registro URI
      if (payload.isEmpty) return null;
      final codigo = payload[0];
      final prefijo = codigo < _prefijosUri.length ? _prefijosUri[codigo] : '';
      return prefijo + utf8.decode(payload.sublist(1));
    }
    if (tnf == 1 && tipo.length == 1 && tipo[0] == 0x54) {
      // 'T': registro de texto con prefijo de idioma
      if (payload.isEmpty) return null;
      final estado = payload[0];
      final longitudIdioma = estado & 0x3F;
      if (payload.length < 1 + longitudIdioma) return null;
      final esUtf16 = (estado & 0x80) != 0;
      final texto = payload.sublist(1 + longitudIdioma);
      if (esUtf16) return String.fromCharCodes(texto);
      return utf8.decode(texto);
    }
    if (tnf == 3) {
      return utf8.decode(tipo);
    }
  } on FormatException {
    return null;
  }
  return null;
}
