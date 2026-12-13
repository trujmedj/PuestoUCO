import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../data/repositorios.dart';
import '../../domain/modelos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';

/// Bandeja de avisos (equivale a las notificaciones push y locales).
class AvisosScreen extends ConsumerStatefulWidget {
  const AvisosScreen({super.key});

  @override
  ConsumerState<AvisosScreen> createState() => _AvisosScreenState();
}

class _AvisosScreenState extends ConsumerState<AvisosScreen> {
  late final AvisosRepository _repo;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(avisosRepositoryProvider);
  }

  @override
  void dispose() {
    // Al salir, se marcan como leídos.
    _repo.marcarLeidos();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final avisos = ref.watch(avisosProvider);
    return Scaffold(
      appBar: BarraPuesto(
        titulo: 'Avisos',
        subtitulo: 'Reservas, préstamos e incidencias',
        acciones: [
          IconButton(
            tooltip: 'Marcar todo como leído',
            onPressed: () => ref.read(avisosRepositoryProvider).marcarLeidos(),
            icon: const Icon(Icons.done_all),
          ),
        ],
      ),
      body: Asincrono<List<Aviso>>(
        valor: avisos,
        builder: (lista) => lista.isEmpty
            ? const Vacio(icono: Icons.notifications_none, texto: 'No tienes avisos.')
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(0, 8, 0, 100),
                itemCount: lista.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final a = lista[i];
                  return ListTile(
                    tileColor: a.leido ? null : AppColors.verdeCampus.withAlpha(18),
                    leading: Icon(
                      a.importante ? Icons.notification_important_outlined : Icons.notifications_none,
                      color: a.importante ? AppColors.ambarTexto : AppColors.azulTinta,
                    ),
                    title: Text(a.titulo, style: TextStyle(fontWeight: a.leido ? FontWeight.w500 : FontWeight.w700)),
                    subtitle: Text('${a.cuerpo}\n${fechaHora(a.fecha)}'),
                    isThreeLine: true,
                  );
                },
              ),
      ),
    );
  }
}
