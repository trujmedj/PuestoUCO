import 'dart:async';

import 'package:nfc_manager/nfc_manager.dart';

import '../domain/etiqueta.dart';

class NfcError implements Exception {
  const NfcError(this.mensaje);
  final String mensaje;

  @override
  String toString() => mensaje;
}

/// Interfaz del NFC (RNF-12): en los tests se sustituye por [NfcServiceFalso].
abstract interface class NfcService {
  Future<bool> disponible();

  /// Espera a que se acerque una etiqueta y devuelve su contenido en texto
  /// (normalmente la URL). Lanza [EtiquetaNoValida] o [NfcError].
  Future<String> leer({Duration timeout = const Duration(seconds: 60)});

  /// Graba una URL en una etiqueta regrabable (CU-23, CU-25).
  Future<void> grabarUrl(String url, {Duration timeout = const Duration(seconds: 60)});

  Future<void> cancelar();
}

/// Implementación real con el plugin nfc_manager (lectura y grabación NDEF).
class NfcManagerService implements NfcService {
  bool _sesionActiva = false;

  @override
  Future<bool> disponible() async {
    try {
      return await NfcManager.instance.isAvailable();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String> leer({Duration timeout = const Duration(seconds: 60)}) async {
    await cancelar();
    final completer = Completer<String>();
    _sesionActiva = true;
    await NfcManager.instance.startSession(
      onDiscovered: (NfcTag tag) async {
        try {
          final ndef = Ndef.from(tag);
          final mensaje = ndef?.cachedMessage;
          if (mensaje == null || mensaje.records.isEmpty) {
            throw const EtiquetaNoValida('etiqueta vacía o sin formato NDEF');
          }
          String? contenido;
          for (final r in mensaje.records) {
            contenido = decodificarRegistroNdef(r.typeNameFormat.index, r.type, r.payload);
            if (contenido != null) break;
          }
          if (contenido == null) throw const EtiquetaNoValida('registro NDEF no reconocido');
          if (!completer.isCompleted) completer.complete(contenido);
        } catch (e) {
          if (!completer.isCompleted) completer.completeError(e);
        } finally {
          await cancelar();
        }
      },
    );
    try {
      return await completer.future.timeout(timeout);
    } on TimeoutException {
      await cancelar();
      throw const NfcError('No se ha detectado ninguna etiqueta.');
    }
  }

  @override
  Future<void> grabarUrl(String url, {Duration timeout = const Duration(seconds: 60)}) async {
    await cancelar();
    final completer = Completer<void>();
    _sesionActiva = true;
    await NfcManager.instance.startSession(
      onDiscovered: (NfcTag tag) async {
        try {
          final ndef = Ndef.from(tag);
          if (ndef == null || !ndef.isWritable) {
            throw const NfcError('Esta etiqueta no se puede grabar. Prueba con otra pegatina.');
          }
          await ndef.write(NdefMessage([NdefRecord.createUri(Uri.parse(url))]));
          if (!completer.isCompleted) completer.complete();
        } catch (e) {
          if (!completer.isCompleted) {
            completer.completeError(e is NfcError ? e : const NfcError('No se pudo grabar la etiqueta.'));
          }
        } finally {
          await cancelar();
        }
      },
    );
    try {
      await completer.future.timeout(timeout);
    } on TimeoutException {
      await cancelar();
      throw const NfcError('No se ha detectado ninguna etiqueta.');
    }
  }

  @override
  Future<void> cancelar() async {
    if (!_sesionActiva) return;
    _sesionActiva = false;
    try {
      await NfcManager.instance.stopSession();
    } catch (_) {
      // La sesión ya estaba cerrada.
    }
  }
}

/// Implementación falsa para tests: devuelve los contenidos de una cola.
class NfcServiceFalso implements NfcService {
  NfcServiceFalso({this.hayNfc = true, List<String>? lecturas}) : lecturas = lecturas ?? [];

  final bool hayNfc;
  final List<String> lecturas;
  final List<String> grabadas = [];

  @override
  Future<bool> disponible() async => hayNfc;

  @override
  Future<String> leer({Duration timeout = const Duration(seconds: 60)}) async {
    if (lecturas.isEmpty) throw const NfcError('No se ha detectado ninguna etiqueta.');
    return lecturas.removeAt(0);
  }

  @override
  Future<void> grabarUrl(String url, {Duration timeout = const Duration(seconds: 60)}) async {
    grabadas.add(url);
  }

  @override
  Future<void> cancelar() async {}
}
