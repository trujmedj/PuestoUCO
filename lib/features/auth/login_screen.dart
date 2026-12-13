import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config.dart';
import '../../core/errores.dart';
import '../../core/theme.dart';
import '../../data/fake/fake_backend.dart' show contrasenaDemo;
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';

/// CU-01 RegistrarUsuario y CU-02 IniciarSesion.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  bool _registro = false;
  bool _cargando = false;
  bool _privacidad = false;
  String? _error;
  bool _pendienteVerificar = false;
  final _formulario = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _correo = TextEditingController();
  final _contrasena = TextEditingController();
  final _repetir = TextEditingController();

  @override
  void dispose() {
    _nombre.dispose();
    _correo.dispose();
    _contrasena.dispose();
    _repetir.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (!_formulario.currentState!.validate()) return;
    if (_registro && !_privacidad) {
      setState(() => _error = 'Tienes que aceptar la política de privacidad.');
      return;
    }
    setState(() {
      _cargando = true;
      _error = null;
    });
    final auth = ref.read(authRepositoryProvider);
    try {
      if (_registro) {
        await auth.registrar(_nombre.text, _correo.text, _contrasena.text);
        if (!mounted) return;
        setState(() {
          _registro = false;
          _pendienteVerificar = true;
        });
        mostrarMensaje(context, 'Te hemos enviado un enlace de verificación a tu correo institucional.');
      } else {
        await auth.iniciarSesion(_correo.text, _contrasena.text);
        // El router redirige solo al detectar la sesión.
      }
    } on AppException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.mensaje;
        _pendienteVerificar = e.codigo == AppException.noVerificada.codigo;
      });
    } catch (e) {
      if (mounted) setState(() => _error = mensajeDeError(e));
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _verificar() async {
    try {
      await ref.read(authRepositoryProvider).reenviarVerificacion(_correo.text);
    } catch (e) {
      if (mounted) setState(() => _error = mensajeDeError(e));
      return;
    }
    if (!mounted) return;
    setState(() {
      _pendienteVerificar = false;
      _error = null;
    });
    mostrarMensaje(
        context,
        AppConfig.usarSupabase
            ? 'Te hemos reenviado el correo de verificación.'
            : 'Cuenta verificada (simulado). Ya puedes iniciar sesión.');
  }

  void _rellenar(String correo) {
    _correo.text = correo;
    _contrasena.text = contrasenaDemo;
    setState(() => _registro = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _formulario,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 12),
                    const Center(child: LogoPuesto()),
                    const SizedBox(height: 10),
                    const Center(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: 'Puesto', style: TextStyle(color: AppColors.azulTinta)),
                          TextSpan(text: 'UCO', style: TextStyle(color: AppColors.verdeCampus)),
                        ]),
                        style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(height: 24),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Iniciar sesión')),
                        ButtonSegment(value: true, label: Text('Registro')),
                      ],
                      selected: {_registro},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => setState(() {
                        _registro = s.first;
                        _error = null;
                      }),
                    ),
                    const SizedBox(height: 18),
                    if (_registro) ...[
                      TextFormField(
                        controller: _nombre,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.person_outline), hintText: 'Nombre y apellidos'),
                        validator: (v) => (v == null || v.trim().length < 3) ? 'Escribe tu nombre' : null,
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: _correo,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.mail_outline), hintText: 'nombre.apellido@uco.es'),
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return 'Escribe tu correo';
                        if (_registro && !AppConfig.esCorreoInstitucional(v)) {
                          return 'Solo se admite el correo @${AppConfig.dominioInstitucional}';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _contrasena,
                      obscureText: true,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.lock_outline),
                        hintText: _registro ? 'Contraseña (mín. 8 caracteres)' : 'Contraseña',
                      ),
                      validator: (v) {
                        if (v == null || v.isEmpty) return 'Escribe la contraseña';
                        if (_registro && v.length < 8) return 'Mínimo 8 caracteres';
                        return null;
                      },
                    ),
                    if (_registro) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _repetir,
                        obscureText: true,
                        decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.lock_outline), hintText: 'Repetir contraseña'),
                        validator: (v) => v != _contrasena.text ? 'Las contraseñas no coinciden' : null,
                      ),
                      CheckboxListTile(
                        value: _privacidad,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        onChanged: (v) => setState(() => _privacidad = v ?? false),
                        title: const Text('Acepto la política de privacidad (RGPD)', style: TextStyle(fontSize: 13.5)),
                      ),
                    ] else
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () => mostrarMensaje(
                              context, 'Recuperación de contraseña disponible cuando se conecte Supabase Auth.'),
                          child: const Text('¿Olvidaste la contraseña?'),
                        ),
                      ),
                    if (_error != null) ...[
                      const SizedBox(height: 6),
                      CajaInfo(texto: _error!, icono: Icons.error_outline, color: AppColors.rojoOcupado),
                    ],
                    if (_pendienteVerificar) ...[
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: _verificar,
                        icon: const Icon(Icons.mark_email_read_outlined),
                        label: Text(AppConfig.usarSupabase
                            ? 'Reenviar el correo de verificación'
                            : 'Simular clic en el enlace de verificación'),
                      ),
                    ],
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: _cargando ? null : _enviar,
                      child: _cargando
                          ? const SizedBox(
                              width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                          : Text(_registro ? 'Crear cuenta' : 'Iniciar sesión'),
                    ),
                    const SizedBox(height: 16),
                    CajaInfo(
                      texto: _registro
                          ? 'Te enviaremos un enlace de verificación al correo institucional.'
                          : 'El registro solo admite correo institucional y exige verificarlo. Solo hay una sesión activa por usuario.',
                      color: _registro ? AppColors.ambarAviso : AppColors.azulTinta,
                    ),
                    const SizedBox(height: 20),
                    const Text('Cuentas de demostración', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        ActionChip(
                          avatar: const Icon(Icons.school_outlined, size: 18),
                          label: const Text('Estudiante (Carlos)'),
                          onPressed: () => _rellenar('i22mohic@uco.es'),
                        ),
                        ActionChip(
                          avatar: const Icon(Icons.badge_outlined, size: 18),
                          label: const Text('Personal de biblioteca'),
                          onPressed: () => _rellenar('biblioteca@uco.es'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    const Text('Universidad de Córdoba · Biblioteca Rabanales',
                        textAlign: TextAlign.center, style: TextStyle(color: AppColors.grisPizarra, fontSize: 12)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
