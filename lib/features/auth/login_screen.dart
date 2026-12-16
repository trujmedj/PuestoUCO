import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config.dart';
import '../../core/errores.dart';
import '../../core/theme.dart';
import '../../data/fake/fake_backend.dart' show contrasenaDemo;
import '../../domain/modelos.dart';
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
  bool _demosAbierto = false;
  String? _demoCargandoEmail;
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
        if (auth.usuarioActual != null) return; // Sesión iniciada directamente si la confirmación está desactivada.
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

  Future<void> _recuperarContrasena() async {
    final enviado = await showDialog<bool>(
      context: context,
      builder: (_) => _DialogoRecuperar(correoInicial: _correo.text.trim()),
    );
    if (enviado == true && mounted) {
      mostrarMensaje(
        context,
        'Si existe una cuenta con ese correo, recibirás un enlace para restablecer la contraseña.',
      );
    }
  }

  Future<void> _entrarDemo(UsuarioDemo usuario) async {
    if (_cargando || _demoCargandoEmail != null) return;
    setState(() {
      _registro = false;
      _error = null;
      _pendienteVerificar = false;
      _demoCargandoEmail = usuario.email;
      _correo.text = usuario.email;
      _contrasena.text = contrasenaDemo;
    });
    try {
      await ref.read(authRepositoryProvider).iniciarSesion(usuario.email, contrasenaDemo);
      // El router redirige solo al detectar la sesión.
    } on AppException catch (e) {
      if (!mounted) return;
      if (e.codigo == AppException.credenciales.codigo) {
        _contrasena.clear();
        setState(() {
          _error = 'La cuenta ${usuario.email} tiene una contraseña personalizada. Introdúcela arriba para entrar.';
        });
      } else {
        setState(() {
          _error = e.mensaje;
          _pendienteVerificar = e.codigo == AppException.noVerificada.codigo;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = mensajeDeError(e));
    } finally {
      if (mounted) setState(() => _demoCargandoEmail = null);
    }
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
                    const Center(child: LogoPuesto(tamano: 84)),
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
                          onPressed: _cargando ? null : _recuperarContrasena,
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
                    _DesplegableDemos(
                      abierto: _demosAbierto,
                      cargandoEmail: _demoCargandoEmail,
                      deshabilitado: _cargando,
                      onAlternar: () {
                        setState(() => _demosAbierto = !_demosAbierto);
                        if (_demosAbierto) ref.invalidate(usuariosDemoProvider);
                      },
                      onElegir: _entrarDemo,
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

/// Botón con desplegable para demos: lista cada usuario registrado en la base
/// de datos e inicia sesión automáticamente al pulsarlo.
class _DesplegableDemos extends ConsumerWidget {
  const _DesplegableDemos({
    required this.abierto,
    required this.cargandoEmail,
    required this.deshabilitado,
    required this.onAlternar,
    required this.onElegir,
  });

  final bool abierto;
  final String? cargandoEmail;
  final bool deshabilitado;
  final VoidCallback onAlternar;
  final ValueChanged<UsuarioDemo> onElegir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          onPressed: deshabilitado ? null : onAlternar,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.science_outlined, size: 20),
              const SizedBox(width: 8),
              const Flexible(
                child: Text('Acceso rápido para demos', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 6),
              Icon(abierto ? Icons.expand_less : Icons.expand_more, size: 20),
            ],
          ),
        ),
        if (abierto) ...[
          const SizedBox(height: 10),
          _ListaUsuariosDemo(
            cargandoEmail: cargandoEmail,
            deshabilitado: deshabilitado || cargandoEmail != null,
            onElegir: onElegir,
          ),
        ],
      ],
    );
  }
}

class _ListaUsuariosDemo extends ConsumerWidget {
  const _ListaUsuariosDemo({
    required this.cargandoEmail,
    required this.deshabilitado,
    required this.onElegir,
  });

  final String? cargandoEmail;
  final bool deshabilitado;
  final ValueChanged<UsuarioDemo> onElegir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usuarios = ref.watch(usuariosDemoProvider);
    return Tarjeta(
      padding: const EdgeInsets.all(12),
      child: usuarios.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (e, _) => Column(
          children: [
            Text(mensajeDeError(e), textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => ref.invalidate(usuariosDemoProvider),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Reintentar'),
            ),
          ],
        ),
        data: (lista) {
          if (lista.isEmpty) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('No hay usuarios registrados en la base de datos.', textAlign: TextAlign.center),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Pulsa un usuario para iniciar sesión automáticamente:',
                style: TextStyle(fontSize: 12.5, color: AppColors.grisPizarra),
              ),
              const SizedBox(height: 8),
              for (final u in lista) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      minimumSize: const Size(double.infinity, 48),
                    ),
                    onPressed: deshabilitado ? null : () => onElegir(u),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 17,
                          backgroundColor: (u.esPersonal ? AppColors.azulTinta : AppColors.verdeCampus).withAlpha(28),
                          child: Icon(
                            u.esPersonal ? Icons.badge_outlined : Icons.school_outlined,
                            size: 18,
                            color: u.esPersonal ? AppColors.azulTinta : AppColors.verdeCampus,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                u.nombre,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.azulTinta),
                              ),
                              Text(
                                '${u.email} · ${u.esPersonal ? 'Personal' : 'Estudiante'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: AppColors.grisPizarra),
                              ),
                            ],
                          ),
                        ),
                        if (cargandoEmail == u.email)
                          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        else
                          const Icon(Icons.login, size: 18, color: AppColors.verdeCampus),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Diálogo de «¿Olvidaste la contraseña?». Es un widget con estado propio para
/// que el controlador del campo viva hasta que termina la animación de cierre
/// (liberarlo antes provocaba la pantalla roja de error).
class _DialogoRecuperar extends ConsumerStatefulWidget {
  const _DialogoRecuperar({required this.correoInicial});

  final String correoInicial;

  @override
  ConsumerState<_DialogoRecuperar> createState() => _DialogoRecuperarState();
}

class _DialogoRecuperarState extends ConsumerState<_DialogoRecuperar> {
  late final TextEditingController _correo = TextEditingController(text: widget.correoInicial);
  final _formulario = GlobalKey<FormState>();
  bool _enviando = false;
  String? _error;

  @override
  void dispose() {
    _correo.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (!_formulario.currentState!.validate()) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).recuperarContrasena(_correo.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = mensajeDeError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Recuperar contraseña'),
      content: SingleChildScrollView(
        child: Form(
          key: _formulario,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Escribe tu correo institucional y te enviaremos un enlace para elegir una contraseña nueva.',
                style: TextStyle(fontSize: 13.5),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _correo,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.mail_outline),
                  hintText: 'nombre.apellido@uco.es',
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return 'Escribe tu correo';
                  if (!AppConfig.esCorreoInstitucional(v)) {
                    return 'Solo se admite el correo @${AppConfig.dominioInstitucional}';
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _enviando ? null : _enviar(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                CajaInfo(texto: _error!, icono: Icons.error_outline, color: AppColors.rojoOcupado),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _enviando ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _enviando ? null : _enviar,
          child: Text(_enviando ? 'Enviando…' : 'Enviar enlace'),
        ),
      ],
    );
  }
}
