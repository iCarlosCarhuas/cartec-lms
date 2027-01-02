import 'package:flutter/material.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/busqueda.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// /cartec-dashboard (solo admin). Aquí la academia decide quién entra.
///
/// Flujo: la persona paga → la academia le pide sus datos → aquí se
/// registra su CORREO con el plan y el pago → recién entonces esa persona
/// puede crear su cuenta con ese correo y entrar. El acceso vence con su
/// fecha (la base lo corta sola) o cuando lo revocas.
///
/// Ocultar la pantalla NO es la seguridad: la API y la base rechazan a
/// quien no sea admin (403), aunque alguien escriba la ruta a mano.
class PantallaCartecDashboard extends StatelessWidget {
  const PantallaCartecDashboard({super.key, required this.dep});
  final Dependencias dep;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Column(children: [
          const ColoredBox(
            color: ColoresCartec.blanco,
            child: Contenido(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                EncabezadoSeccion(
                  nivel: 1,
                  titulo: 'CARTEC Dashboard',
                  subtitulo: 'Quién puede entrar al aula, hasta cuándo, y los pagos que registraste.',
                ),
                SizedBox(height: Espacio.l),
                TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    Tab(icon: Icon(Icons.how_to_reg_outlined), text: 'Accesos'),
                    Tab(icon: Icon(Icons.receipt_long_outlined), text: 'Pagos'),
                    Tab(icon: Icon(Icons.sell_outlined), text: 'Planes'),
                    Tab(icon: Icon(Icons.groups_outlined), text: 'Equipo'),
                  ],
                ),
              ]),
            ),
          ),
          Expanded(
            child: TabBarView(children: [
              _Accesos(dep: dep),
              _Pagos(dep: dep),
              _Planes(dep: dep),
              _Equipo(dep: dep),
            ]),
          ),
        ]),
      );
}

// ------------------------------ Accesos ------------------------------

class _Accesos extends StatefulWidget {
  const _Accesos({required this.dep});
  final Dependencias dep;
  @override
  State<_Accesos> createState() => _AccesosState();
}

class _AccesosState extends State<_Accesos> {
  Key _clave = UniqueKey();
  String _buscar = '';
  String? _estado;
  final Set<String> _ocupados = {};

  void _recargar() => setState(() => _clave = UniqueKey());

  Future<void> _nuevo() async {
    final datos = await showDialog<(String, String)>(context: context, builder: (_) => const _DialogoPersona(titulo: 'Nuevo acceso'));
    if (datos == null || !mounted) return;
    final periodo = await pedirPeriodo(context, widget.dep, titulo: 'Periodo de ${datos.$2}');
    if (periodo == null || !mounted) return;
    try {
      final dado = await widget.dep.repo.autorizar(email: datos.$1, nombre: datos.$2, periodo: periodo);
      if (mounted) {
        avisar(context,
            'Listo: ${datos.$1} ya puede crear su cuenta. Su acceso vence el ${fechaCorta(dado.vence)}.',
            exito: true);
      }
      _recargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  Future<void> _accion(AlumnoAutorizado a, Future<void> Function() hacer, String ok) async {
    setState(() => _ocupados.add(a.id));
    try {
      await hacer();
      if (mounted) avisar(context, ok, exito: true);
      _recargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _ocupados.remove(a.id));
    }
  }

  Future<void> _renovar(AlumnoAutorizado a) async {
    final periodo = await pedirPeriodo(context, widget.dep, titulo: 'Renovar a ${a.nombre}');
    if (periodo == null || !mounted) return;
    setState(() => _ocupados.add(a.id));
    try {
      final dado = await widget.dep.repo.renovarAcceso(a.id, periodo);
      if (mounted) avisar(context, 'Renovado: del ${fechaCorta(dado.inicio)} al ${fechaCorta(dado.vence)}.', exito: true);
      _recargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _ocupados.remove(a.id));
    }
  }

  Future<void> _editar(AlumnoAutorizado a) async {
    final datos = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _DialogoPersona(titulo: 'Editar acceso', email: a.email, nombre: a.nombre, correoFijo: a.cuentaCreada),
    );
    if (datos == null || !mounted) return;
    await _accion(a, () => widget.dep.repo.editarAutorizado(a.id, email: datos.$1, nombre: datos.$2), 'Datos guardados.');
  }

  Future<void> _revocar(AlumnoAutorizado a) async {
    final motivo = await _pedirMotivo(context, a.nombre);
    if (motivo == null || !mounted) return;
    await _accion(a, () => widget.dep.repo.revocarAcceso(a.id, motivo: motivo),
        'Acceso de ${a.nombre} desactivado. Ya no puede entrar.');
  }

  Future<void> _verPerfil(AlumnoAutorizado a) => showDialog<void>(
        context: context,
        builder: (d) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 760),
            child: _PerfilAlumno(dep: widget.dep, alumno: a),
          ),
        ),
      );

  Future<void> _verPagos(AlumnoAutorizado a) => showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text('Pagos de ${a.nombre}'),
          content: SizedBox(
            width: 460,
            child: VistaAsincrona<List<PagoHistorial>>(
              cargar: () => widget.dep.repo.pagos(autorizadoId: a.id),
              esVacio: (l) => l.isEmpty,
              vacio: const EstadoVacio(icono: Icons.receipt_long_outlined, titulo: 'Sin pagos registrados'),
              construir: (context, pagos, _) => ListView(shrinkWrap: true, children: [for (final p in pagos) _FilaPago(p: p)]),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cerrar'))],
        ),
      );

  @override
  Widget build(BuildContext context) => VistaAsincrona<List<AlumnoAutorizado>>(
        key: _clave,
        cargar: widget.dep.repo.autorizados,
        esVacio: (l) => l.isEmpty,
        vacio: EstadoVacio(
          icono: Icons.how_to_reg_outlined,
          titulo: 'Todavía no registraste ningún correo',
          mensaje: 'Cuando alguien pague, registra aquí su correo con su plan. Recién entonces podrá crear su cuenta.',
          accion: FilledButton.icon(onPressed: _nuevo, icon: const Icon(Icons.person_add_alt), label: const Text('Nuevo acceso')),
        ),
        construir: (context, todos, recargar) {
          // Sin tildes y perdonando una letra: "jose perz" encuentra a José Pérez.
          final lista = filtrar(todos.where((a) => _estado == null || a.estado == _estado).toList(), _buscar,
              (a) => '${a.codigo} ${a.email} ${a.nombre}');
          final porVencer = todos.where((a) => a.estado == 'por_vencer').length;
          final vencidos = todos.where((a) => a.estado == 'vencido').length;
          final vigentes = todos.where((a) => a.estado == 'vigente' || a.estado == 'por_vencer').length;
          return RefreshIndicator(
            onRefresh: recargar,
            child: ListView(children: [
              Contenido(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  GrillaCifras(hijos: [
                    TarjetaCifra(icono: Icons.verified_user_outlined, valor: '$vigentes', etiqueta: 'con acceso', oscura: true),
                    TarjetaCifra(icono: Icons.schedule, valor: '$porVencer', etiqueta: 'vencen en 7 días'),
                    TarjetaCifra(icono: Icons.event_busy, valor: '$vencidos', etiqueta: 'vencidos'),
                  ]),
                  const SizedBox(height: Espacio.xl),
                  Wrap(spacing: Espacio.m, runSpacing: Espacio.m, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    FilledButton.icon(onPressed: _nuevo, icon: const Icon(Icons.person_add_alt), label: const Text('Nuevo acceso')),
                    SizedBox(
                      width: 320,
                      child: TextField(
                        decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Buscar por código, correo o nombre'),
                        onChanged: (v) => setState(() => _buscar = v),
                      ),
                    ),
                  ]),
                  const SizedBox(height: Espacio.m),
                  Wrap(spacing: Espacio.s, runSpacing: Espacio.s, children: [
                    for (final (v, t) in const [
                      (null, 'Todos'),
                      ('vigente', 'Vigentes'),
                      ('por_vencer', 'Por vencer'),
                      ('vencido', 'Vencidos'),
                      ('programado', 'Programados'),
                      ('revocado', 'Revocados'),
                    ])
                      ChoiceChip(label: Text(t), selected: _estado == v, onSelected: (_) => setState(() => _estado = v)),
                  ]),
                  if (lista.isEmpty && (todos.isNotEmpty))
                    const Padding(
                      padding: EdgeInsets.only(top: Espacio.l),
                      child: EstadoVacio(icono: Icons.search_off, titulo: 'Nadie coincide', mensaje: 'Prueba con otra palabra o quita el filtro.'),
                    ),
                  const SizedBox(height: Espacio.l),
                  for (final a in lista) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(Espacio.l),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(child: Text(a.nombre, style: Theme.of(context).textTheme.titleMedium)),
                            _insigniaAcceso(a),
                          ]),
                          if (a.codigo.isNotEmpty)
                            SelectableText(a.codigo,
                                style: const TextStyle(fontWeight: FontWeight.w700, color: ColoresCartec.doradoTexto, letterSpacing: 0.5)),
                          Text(a.email, style: const TextStyle(color: ColoresCartec.gris)),
                          const SizedBox(height: Espacio.xs),
                          Text(a.vence == null
                              ? 'Sin periodo'
                              : '${a.plan ?? 'Plan'} · del ${fechaCorta(a.inicio)} al ${fechaCorta(a.vence)}'),
                          Text(a.cuentaCreada ? 'Ya creó su cuenta' : 'Todavía no creó su cuenta',
                              style: const TextStyle(color: ColoresCartec.gris)),
                          if (a.motivoRevocacion != null) Text('Motivo: ${a.motivoRevocacion}'),
                          const SizedBox(height: Espacio.m),
                          Wrap(spacing: Espacio.s, runSpacing: Espacio.s, children: [
                            if (!a.revocado)
                              FilledButton.tonalIcon(
                                onPressed: _ocupados.contains(a.id) ? null : () => _renovar(a),
                                icon: const Icon(Icons.autorenew),
                                label: const Text('Renovar y registrar pago'),
                              ),
                            OutlinedButton.icon(
                                onPressed: () => _verPerfil(a), icon: const Icon(Icons.badge_outlined), label: const Text('Perfil')),
                            OutlinedButton.icon(
                                onPressed: () => _verPagos(a), icon: const Icon(Icons.receipt_long_outlined), label: const Text('Pagos')),
                            OutlinedButton.icon(
                                onPressed: _ocupados.contains(a.id) ? null : () => _editar(a),
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text('Editar')),
                            if (a.revocado)
                              OutlinedButton.icon(
                                onPressed: _ocupados.contains(a.id)
                                    ? null
                                    : () => _accion(a, () => widget.dep.repo.restaurarAcceso(a.id), 'Acceso de ${a.nombre} restaurado.'),
                                icon: const Icon(Icons.restore),
                                label: const Text('Restaurar'),
                              )
                            else
                              TextButton.icon(
                                style: TextButton.styleFrom(foregroundColor: ColoresCartec.error),
                                onPressed: _ocupados.contains(a.id) ? null : () => _revocar(a),
                                icon: const Icon(Icons.block),
                                label: const Text('Revocar'),
                              ),
                          ]),
                        ]),
                      ),
                    ),
                    const SizedBox(height: Espacio.m),
                  ],
                ]),
              ),
            ]),
          );
        },
      );
}

/// Todo de un alumno en una vista: código, acceso, periodos, pagos, cursos
/// con su avance y cuánto abre los materiales.
class _PerfilAlumno extends StatelessWidget {
  const _PerfilAlumno({required this.dep, required this.alumno});
  final Dependencias dep;
  final AlumnoAutorizado alumno;

  Widget _titulo(BuildContext context, String t) => Padding(
        padding: const EdgeInsets.only(top: Espacio.l, bottom: Espacio.s),
        child: Text(t, style: Theme.of(context).textTheme.titleMedium),
      );

  @override
  Widget build(BuildContext context) => VistaAsincrona<(PerfilAlumno, List<PagoHistorial>)>(
        cargar: () async => (await dep.repo.perfilAlumno(alumno.id), await dep.repo.pagos(autorizadoId: alumno.id)),
        construir: (context, datos, _) {
          final (p, pagos) = datos;
          return ListView(padding: const EdgeInsets.all(Espacio.xl), shrinkWrap: true, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: ColoresCartec.azulMarino,
                child: Text(p.nombre.isEmpty ? '?' : p.nombre.characters.first.toUpperCase(),
                    style: const TextStyle(color: ColoresCartec.crema, fontSize: 22, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: Espacio.l),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.nombre, style: Theme.of(context).textTheme.titleLarge),
                  SelectableText(p.codigo,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: ColoresCartec.doradoTexto, letterSpacing: 0.5)),
                  SelectableText(p.email, style: const TextStyle(color: ColoresCartec.gris)),
                ]),
              ),
              IconButton(tooltip: 'Cerrar', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
            ]),
            const SizedBox(height: Espacio.m),
            Wrap(spacing: Espacio.s, runSpacing: Espacio.s, children: [
              _insigniaAcceso(alumno),
              Insignia(p.cuentaCreada ? 'Cuenta creada' : 'Sin cuenta todavía',
                  tono: p.cuentaCreada ? TonoInsignia.exito : TonoInsignia.neutro),
              Insignia('Alta ${fechaCorta(p.alta)}', tono: TonoInsignia.neutro),
            ]),
            if (p.motivoRevocacion != null) ...[
              const SizedBox(height: Espacio.s),
              Text('Revocado el ${fechaCorta(p.revocadoEn)}: ${p.motivoRevocacion}'),
            ],
            _titulo(context, 'Periodos'),
            if (p.periodos.isEmpty) const Text('Sin periodos.', style: TextStyle(color: ColoresCartec.gris)),
            for (final x in p.periodos)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(x.cancelada ? Icons.cancel_outlined : Icons.event_available_outlined),
                title: Text('${x.plan}: del ${fechaCorta(x.inicio)} al ${fechaCorta(x.vence)}'),
                subtitle: x.cancelada ? const Text('Cancelado') : null,
              ),
            _titulo(context, 'Pagos'),
            if (pagos.isEmpty) const Text('Sin pagos registrados.', style: TextStyle(color: ColoresCartec.gris)),
            for (final x in pagos) _FilaPago(p: x),
            _titulo(context, 'Cursos'),
            if (p.cursos.isEmpty)
              Text(p.cuentaCreada ? 'Todavía no se inscribe en ningún curso.' : 'Verá sus cursos cuando cree su cuenta.',
                  style: const TextStyle(color: ColoresCartec.gris)),
            for (final c in p.cursos)
              Padding(
                padding: const EdgeInsets.only(bottom: Espacio.m),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(c.titulo, style: const TextStyle(fontWeight: FontWeight.w600))),
                    if (c.certificado != null)
                      Insignia('Certificado', tono: TonoInsignia.exito, icono: Icons.workspace_premium_outlined),
                  ]),
                  const SizedBox(height: Espacio.xs),
                  LinearProgressIndicator(
                    value: c.lecciones == 0 ? 0 : c.completadas / c.lecciones,
                    semanticsLabel: 'Avance en ${c.titulo}',
                  ),
                  Text('${c.completadas} de ${c.lecciones} lecciones · desde ${fechaCorta(c.inscritoEn)}',
                      style: const TextStyle(color: ColoresCartec.gris)),
                ]),
              ),
            _titulo(context, 'Materiales'),
            Text(p.aperturas30Dias == 0
                ? 'No abrió materiales en los últimos 30 días.'
                : 'Abrió materiales ${p.aperturas30Dias} veces en los últimos 30 días (la última, el ${fechaCorta(p.ultimaApertura)}).'),
          ]);
        },
      );
}

Insignia _insigniaAcceso(AlumnoAutorizado a) => switch (a.estado) {
      'vigente' => Insignia('Vigente · ${a.diasRestantes} días', tono: TonoInsignia.exito, icono: Icons.check),
      'por_vencer' => Insignia(a.diasRestantes == 0 ? 'Vence hoy' : 'Vence en ${a.diasRestantes} días',
          tono: TonoInsignia.aviso, icono: Icons.schedule),
      'vencido' => const Insignia('Vencido', tono: TonoInsignia.error, icono: Icons.event_busy),
      'revocado' => const Insignia('Revocado', tono: TonoInsignia.error, icono: Icons.block),
      'programado' => const Insignia('Empieza pronto', tono: TonoInsignia.neutro, icono: Icons.event),
      _ => const Insignia('Sin periodo', tono: TonoInsignia.neutro),
    };

Future<String?> _pedirMotivo(BuildContext context, String nombre) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text('Revocar el acceso de $nombre'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Deja de entrar al instante. Puedes restaurarlo después. La persona verá el motivo al intentar ingresar.'),
        const SizedBox(height: Espacio.m),
        TextField(
          controller: c,
          maxLength: 300,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Motivo (opcional)', hintText: 'Ej.: pidió la baja'),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: ColoresCartec.error),
          onPressed: () => Navigator.pop(d, c.text),
          child: const Text('Revocar'),
        ),
      ],
    ),
  );
}

final _correoValido = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Correo + nombre. Devuelve (correo, nombre) o null.
class _DialogoPersona extends StatefulWidget {
  const _DialogoPersona({required this.titulo, this.email, this.nombre, this.correoFijo = false});
  final String titulo;
  final String? email, nombre;
  final bool correoFijo;
  @override
  State<_DialogoPersona> createState() => _DialogoPersonaState();
}

class _DialogoPersonaState extends State<_DialogoPersona> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email ?? '');
  late final _nombre = TextEditingController(text: widget.nombre ?? '');

  @override
  void dispose() {
    _email.dispose();
    _nombre.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.titulo),
        content: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              controller: _email,
              enabled: !widget.correoFijo,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Correo con el que creará su cuenta',
                helperText: widget.correoFijo ? 'Ya creó su cuenta con este correo: no se puede cambiar.' : null,
              ),
              validator: (v) => _correoValido.hasMatch((v ?? '').trim()) ? null : 'Escribe un correo válido',
            ),
            const SizedBox(height: Espacio.m),
            TextFormField(
              controller: _nombre,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nombre y apellido'),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Escribe su nombre' : null,
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              if (_form.currentState!.validate()) Navigator.pop(context, (_email.text.trim().toLowerCase(), _nombre.text.trim()));
            },
            child: const Text('Continuar'),
          ),
        ],
      );
}

// ------------------------------ Pagos ------------------------------

class _Pagos extends StatefulWidget {
  const _Pagos({required this.dep});
  final Dependencias dep;
  @override
  State<_Pagos> createState() => _PagosState();
}

class _PagosState extends State<_Pagos> {
  String _busca = '';
  String? _metodo;

  @override
  Widget build(BuildContext context) => VistaAsincrona<List<PagoHistorial>>(
        cargar: widget.dep.repo.pagos,
        esVacio: (l) => l.isEmpty,
        vacio: const EstadoVacio(icono: Icons.receipt_long_outlined, titulo: 'Todavía no hay pagos registrados'),
        construir: (context, todos, recargar) {
          final pagos = filtrar(todos.where((p) => _metodo == null || p.metodo == _metodo).toList(), _busca,
              (p) => [p.nombre, p.plan, _FilaPago._metodo(p.metodo), p.referencia ?? '', p.registradoPor ?? ''].join(' '));
          final total = pagos.fold<int>(0, (s, p) => s + p.montoCentimos);
          final metodos = {for (final p in todos) p.metodo}.toList()..sort();
          return RefreshIndicator(
            onRefresh: recargar,
            child: ListView(children: [
              Contenido(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  GrillaCifras(hijos: [
                    TarjetaCifra(
                        icono: Icons.payments_outlined,
                        valor: dinero(total),
                        etiqueta: pagos.length == todos.length ? 'registrado' : 'en lo filtrado',
                        oscura: true),
                    TarjetaCifra(icono: Icons.receipt_long_outlined, valor: '${pagos.length}', etiqueta: 'pagos'),
                  ]),
                  const SizedBox(height: Espacio.l),
                  Wrap(spacing: Espacio.m, runSpacing: Espacio.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    SizedBox(
                      width: 320,
                      child: BarraBusqueda(pista: 'Buscar alumno, plan u operación', alCambiar: (v) => setState(() => _busca = v)),
                    ),
                    ChoiceChip(label: const Text('Todos'), selected: _metodo == null, onSelected: (_) => setState(() => _metodo = null)),
                    for (final m in metodos)
                      ChoiceChip(label: Text(_FilaPago._metodo(m)), selected: _metodo == m, onSelected: (_) => setState(() => _metodo = m)),
                  ]),
                  const SizedBox(height: Espacio.l),
                  if (pagos.isEmpty) const EstadoVacio(icono: Icons.search_off, titulo: 'Ningún pago coincide'),
                  for (final p in pagos) Card(child: _FilaPago(p: p, conNombre: true)),
                ]),
              ),
            ]),
          );
        },
      );
}

class _FilaPago extends StatelessWidget {
  const _FilaPago({required this.p, this.conNombre = false});
  final PagoHistorial p;
  final bool conNombre;

  static String _metodo(String m) => switch (m) {
        'efectivo' => 'Efectivo',
        'yape' => 'Yape',
        'plin' => 'Plin',
        'transferencia' => 'Transferencia',
        'tarjeta' => 'Tarjeta',
        _ => 'Otro',
      };

  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.payments_outlined),
        title: Text('${dinero(p.montoCentimos, p.moneda)} · ${_metodo(p.metodo)}${conNombre ? ' · ${p.nombre}' : ''}'),
        subtitle: Text([
          '${p.plan}: del ${fechaCorta(p.inicio)} al ${fechaCorta(p.vence)}',
          'Pagado el ${fechaCorta(p.pagadoEn)}${p.registradoPor != null ? ', lo registró ${p.registradoPor}' : ''}',
          if (p.referencia != null) 'Operación: ${p.referencia}',
        ].join('\n')),
        isThreeLine: true,
      );
}

// ------------------------------ Equipo ------------------------------

class _Equipo extends StatefulWidget {
  const _Equipo({required this.dep});
  final Dependencias dep;
  @override
  State<_Equipo> createState() => _EquipoState();
}

class _EquipoState extends State<_Equipo> {
  Key _clave = UniqueKey();
  final _email = TextEditingController();
  String _rol = 'docente';
  String _busca = '';
  bool _enviando = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _dar() async {
    final correo = _email.text.trim().toLowerCase();
    if (!_correoValido.hasMatch(correo)) return avisar(context, 'Escribe un correo válido.');
    setState(() => _enviando = true);
    try {
      await widget.dep.repo.darRolPorCorreo(correo, _rol);
      if (mounted) {
        avisar(context,
            'Listo. Si $correo ya tiene cuenta, ya es ${_rol == 'admin' ? 'admin' : 'docente'}; si no, lo será cuando la cree con ese correo.',
            exito: true);
      }
      _email.clear();
      setState(() => _clave = UniqueKey());
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(children: [
        Contenido(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const EncabezadoSeccion(
              titulo: 'Docentes y administradores',
              subtitulo: 'No necesitan suscripción. Un admin puede entrar a este dashboard; un docente no.',
            ),
            const SizedBox(height: Espacio.l),
            Wrap(spacing: Espacio.m, runSpacing: Espacio.m, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(
                width: 300,
                child: TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Correo', prefixIcon: Icon(Icons.mail_outline)),
                ),
              ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'docente', label: Text('Docente')),
                  ButtonSegment(value: 'admin', label: Text('Admin')),
                ],
                selected: {_rol},
                onSelectionChanged: (v) => setState(() => _rol = v.first),
              ),
              FilledButton(onPressed: _enviando ? null : _dar, child: const Text('Dar rol')),
            ]),
            const SizedBox(height: Espacio.xl),
            VistaAsincrona<List<Miembro>>(
              key: _clave,
              cargar: () async => (await widget.dep.repo.miembros()).where((m) => m.roles.any((r) => r != 'alumno')).toList(),
              esVacio: (l) => l.isEmpty,
              vacio: const EstadoVacio(icono: Icons.groups_outlined, titulo: 'Todavía no hay equipo'),
              construir: (context, todo, _) {
                final equipo = filtrar(todo, _busca, (m) => '${m.nombre} ${m.roles.join(' ')}');
                return Column(children: [
                if (todo.length > 5)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Espacio.m),
                    child: BarraBusqueda(pista: 'Buscar en el equipo', alCambiar: (v) => setState(() => _busca = v)),
                  ),
                for (final m in equipo)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: Text(m.nombre),
                      subtitle: Text(m.roles.where((r) => r != 'alumno').map((r) => r == 'admin' ? 'Admin' : 'Docente').join(' · ')),
                    ),
                  ),
                const SizedBox(height: Espacio.s),
                const Text('Para quitar un rol, usa Institución → Miembros y roles.', style: TextStyle(color: ColoresCartec.gris)),
              ]);
              },
            ),
          ]),
        ),
      ]);
}

// ------------------------------ Planes ------------------------------

class _Planes extends StatefulWidget {
  const _Planes({required this.dep});
  final Dependencias dep;
  @override
  State<_Planes> createState() => _PlanesState();
}

class _PlanesState extends State<_Planes> {
  Key _clave = UniqueKey();
  bool get _esAdmin => widget.dep.perfil.esAdmin;

  Future<void> _crear() async {
    final creado = await showDialog<bool>(context: context, builder: (_) => _DialogoPlan(dep: widget.dep));
    if (creado == true) setState(() => _clave = UniqueKey());
  }

  Future<void> _activar(PlanSuscripcion p, bool activo) async {
    try {
      await widget.dep.repo.activarPlan(p.id, activo);
      setState(() => _clave = UniqueKey());
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<List<PlanSuscripcion>>(
        key: _clave,
        cargar: widget.dep.repo.planes,
        esVacio: (l) => l.isEmpty,
        vacio: EstadoVacio(
          icono: Icons.sell_outlined,
          titulo: 'Todavía no hay planes',
          mensaje: _esAdmin
              ? 'Crea al menos uno (por ejemplo, "Mensual", 30 días) para poder dar accesos.'
              : 'Pide a un administrador que cree un plan.',
          accion: _esAdmin
              ? FilledButton.icon(onPressed: _crear, icon: const Icon(Icons.add), label: const Text('Crear plan'))
              : null,
        ),
        construir: (context, planes, recargar) => ListView(children: [
          Contenido(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (_esAdmin)
                FilledButton.icon(onPressed: _crear, icon: const Icon(Icons.add), label: const Text('Crear plan')),
              const SizedBox(height: Espacio.l),
              for (final p in planes)
                Card(
                  child: SwitchListTile(
                    title: Text(p.nombre),
                    subtitle: Text('${p.duracionDias} días · ${dinero(p.precioCentimos, p.moneda)}'
                        '${p.activo ? '' : ' · desactivado'}'),
                    value: p.activo,
                    onChanged: _esAdmin ? (v) => _activar(p, v) : null,
                  ),
                ),
              const SizedBox(height: Espacio.m),
              const Text(
                'Un plan desactivado ya no se ofrece al aceptar o renovar, pero no afecta a quien ya lo tiene.',
                style: TextStyle(color: ColoresCartec.gris),
              ),
            ]),
          ),
        ]),
      );
}

/// "50", "50.5" o "50,50" → 5050 céntimos. null si no es un monto válido.
int? centimosDesdeTexto(String texto) {
  final t = texto.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,7}(\.\d{1,2})?$').hasMatch(t)) return null;
  return (double.parse(t) * 100).round();
}

class _DialogoPlan extends StatefulWidget {
  const _DialogoPlan({required this.dep});
  final Dependencias dep;
  @override
  State<_DialogoPlan> createState() => _DialogoPlanState();
}

class _DialogoPlanState extends State<_DialogoPlan> {
  final _form = GlobalKey<FormState>();
  final _nombre = TextEditingController(text: 'Mensual');
  final _dias = TextEditingController(text: '30');
  final _precio = TextEditingController();
  bool _guardando = false;

  @override
  void dispose() {
    _nombre.dispose();
    _dias.dispose();
    _precio.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _guardando = true);
    try {
      await widget.dep.repo.crearPlan(
          nombre: _nombre.text.trim(), duracionDias: int.parse(_dias.text.trim()), precioCentimos: centimosDesdeTexto(_precio.text)!);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Nuevo plan'),
        content: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              controller: _nombre,
              decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Mensual, Ciclo, Anual...'),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Escribe un nombre' : null,
            ),
            const SizedBox(height: Espacio.m),
            TextFormField(
              controller: _dias,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Duración en días'),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                return (n == null || n < 1 || n > 1825) ? 'Entre 1 y 1825 días' : null;
              },
            ),
            const SizedBox(height: Espacio.m),
            TextFormField(
              controller: _precio,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Precio', prefixText: 'S/ '),
              validator: (v) => centimosDesdeTexto(v ?? '') == null ? 'Escribe un monto, por ejemplo 80 o 80.50' : null,
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: _guardando ? null : _guardar, child: const Text('Crear')),
        ],
      );
}

// ------------------------------ Periodo + pago ------------------------------

/// Diálogo para dar o renovar el acceso: plan, desde cuándo y el pago recibido.
/// Devuelve null si se cancela.
Future<PeriodoNuevo?> pedirPeriodo(BuildContext context, Dependencias dep, {required String titulo}) async {
  final List<PlanSuscripcion> planes;
  try {
    planes = (await dep.repo.planes()).where((p) => p.activo).toList();
  } catch (e) {
    if (context.mounted) avisar(context, e);
    return null;
  }
  if (!context.mounted) return null;
  if (planes.isEmpty) {
    avisar(context, 'Primero crea un plan en la pestaña Planes.');
    return null;
  }
  return showDialog<PeriodoNuevo>(context: context, builder: (_) => _DialogoPeriodo(titulo: titulo, planes: planes));
}

class _DialogoPeriodo extends StatefulWidget {
  const _DialogoPeriodo({required this.titulo, required this.planes});
  final String titulo;
  final List<PlanSuscripcion> planes;
  @override
  State<_DialogoPeriodo> createState() => _DialogoPeriodoState();
}

class _DialogoPeriodoState extends State<_DialogoPeriodo> {
  final _form = GlobalKey<FormState>();
  late PlanSuscripcion _plan = widget.planes.first;
  DateTime? _inicio; // null = hoy (o después de lo que ya tiene pagado)
  bool _conPago = true;
  String _metodo = 'yape';
  late final _monto = TextEditingController(text: (_plan.precioCentimos / 100).toStringAsFixed(2));
  final _referencia = TextEditingController();

  static const _metodos = [
    ('efectivo', 'Efectivo'),
    ('yape', 'Yape'),
    ('plin', 'Plin'),
    ('transferencia', 'Transferencia'),
    ('tarjeta', 'Tarjeta'),
    ('otro', 'Otro'),
  ];

  @override
  void dispose() {
    _monto.dispose();
    _referencia.dispose();
    super.dispose();
  }

  String? get _inicioIso => _inicio == null
      ? null
      : '${_inicio!.year.toString().padLeft(4, '0')}-${_inicio!.month.toString().padLeft(2, '0')}-${_inicio!.day.toString().padLeft(2, '0')}';

  Future<void> _elegirInicio() async {
    final hoy = DateTime.now();
    final f = await showDatePicker(
      context: context,
      initialDate: _inicio ?? hoy,
      firstDate: hoy.subtract(const Duration(days: 60)),
      lastDate: hoy.add(const Duration(days: 365)),
      helpText: 'Primer día de acceso',
    );
    if (f != null) setState(() => _inicio = f);
  }

  void _listo() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      PeriodoNuevo(
        planId: _plan.id,
        inicio: _inicioIso,
        metodo: _conPago ? _metodo : null,
        montoCentimos: _conPago ? centimosDesdeTexto(_monto.text) : null,
        referencia: _conPago ? _referencia.text : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.titulo),
        content: SizedBox(
          width: 420,
          child: Form(
            key: _form,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                DropdownButtonFormField<PlanSuscripcion>(
                  initialValue: _plan,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Plan'),
                  items: [for (final p in widget.planes) DropdownMenuItem(value: p, child: Text(p.resumen))],
                  onChanged: (p) => setState(() {
                    _plan = p!;
                    _monto.text = (p.precioCentimos / 100).toStringAsFixed(2);
                  }),
                ),
                const SizedBox(height: Espacio.m),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event),
                  title: Text(_inicio == null ? 'Empieza hoy' : 'Empieza el ${fechaCorta(_inicioIso)}'),
                  subtitle: const Text('Si aún tiene días pagados, empieza al terminar esos días.'),
                  trailing: TextButton(onPressed: _elegirInicio, child: const Text('Cambiar')),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Registrar el pago'),
                  subtitle: const Text('Apágalo solo si es una beca o cortesía.'),
                  value: _conPago,
                  onChanged: (v) => setState(() => _conPago = v),
                ),
                if (_conPago) ...[
                  DropdownButtonFormField<String>(
                    initialValue: _metodo,
                    decoration: const InputDecoration(labelText: 'Cómo pagó'),
                    items: [for (final (v, e) in _metodos) DropdownMenuItem(value: v, child: Text(e))],
                    onChanged: (v) => setState(() => _metodo = v!),
                  ),
                  const SizedBox(height: Espacio.m),
                  TextFormField(
                    controller: _monto,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Monto recibido', prefixText: 'S/ '),
                    validator: (v) => centimosDesdeTexto(v ?? '') == null ? 'Escribe un monto, por ejemplo 80 o 80.50' : null,
                  ),
                  const SizedBox(height: Espacio.m),
                  TextFormField(
                    controller: _referencia,
                    maxLength: 120,
                    decoration: const InputDecoration(labelText: 'N.° de operación (opcional)'),
                  ),
                ],
              ]),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: _listo, child: const Text('Guardar acceso')),
        ],
      );
}
