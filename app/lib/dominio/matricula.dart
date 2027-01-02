/// Matrícula por grupos: periodo → grupo → cursos con horario; alumnos
/// matriculados en un grupo por periodo.
library;

const diasSemana = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];
const diasCortos = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

const turnos = <(String, String)>[('manana', 'Mañana'), ('tarde', 'Tarde'), ('noche', 'Noche'), ('otro', 'Otro')];
String turnoLegible(String? t) => turnos.firstWhere((x) => x.$1 == t, orElse: () => ('', '')).$2;

class DocenteACargo {
  final String usuarioId, nombre;
  DocenteACargo.fromJson(Map<String, dynamic> j)
      : usuarioId = j['usuario_id'] as String,
        nombre = j['nombre'] as String;
}

class Horario {
  final String id, inicio, fin;
  final int dia;
  final String? lugar;
  Horario.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        dia = (j['dia'] as num).toInt(),
        inicio = j['inicio'] as String,
        fin = j['fin'] as String,
        lugar = j['lugar'] as String?;
  String get legible => '${diasCortos[dia - 1]} $inicio–$fin${lugar == null ? '' : ' · $lugar'}';
}

class CursoDeGrupo {
  final String cursoId, titulo;
  final List<DocenteACargo> docentes;
  final List<Horario> horarios;
  CursoDeGrupo.fromJson(Map<String, dynamic> j)
      : cursoId = j['curso_id'] as String,
        titulo = j['titulo'] as String,
        docentes = [for (final d in (j['docentes'] as List).cast<Map<String, dynamic>>()) DocenteACargo.fromJson(d)],
        horarios = [for (final h in (j['horarios'] as List).cast<Map<String, dynamic>>()) Horario.fromJson(h)];
}

class Grupo {
  final String id, nombre;
  final String? turno;
  final int? cupo;
  final int alumnos;
  final List<CursoDeGrupo> cursos;
  Grupo.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        nombre = j['nombre'] as String,
        turno = j['turno'] as String?,
        cupo = (j['cupo'] as num?)?.toInt(),
        alumnos = (j['alumnos'] as num).toInt(),
        cursos = [for (final c in (j['cursos'] as List).cast<Map<String, dynamic>>()) CursoDeGrupo.fromJson(c)];
  String get titulo => turno == null ? nombre : '$nombre · ${turnoLegible(turno)}';
  bool get lleno => cupo != null && alumnos >= cupo!;
}

class Periodo {
  final String id, nombre, inicio, fin;
  final String? planId, plan;
  final bool vigente;
  final List<Grupo> grupos;
  Periodo.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        nombre = j['nombre'] as String,
        inicio = j['inicio'] as String,
        fin = j['fin'] as String,
        planId = j['plan_id'] as String?,
        plan = j['plan'] as String?,
        vigente = j['vigente'] as bool,
        grupos = [for (final g in (j['grupos'] as List).cast<Map<String, dynamic>>()) Grupo.fromJson(g)];
  int get alumnos => grupos.fold(0, (s, g) => s + g.alumnos);
}

class EstructuraMatricula {
  final bool porGrupos;
  final String hoy;
  final List<Periodo> periodos;
  EstructuraMatricula.fromJson(Map<String, dynamic> j)
      : porGrupos = j['matricula_por_grupos'] as bool,
        hoy = j['hoy'] as String,
        periodos = [for (final p in (j['periodos'] as List).cast<Map<String, dynamic>>()) Periodo.fromJson(p)];
}

class MatriculaActual {
  final String matriculaId, grupoId, grupo, periodoId, periodo;
  final String? turno;
  MatriculaActual.fromJson(Map<String, dynamic> j)
      : matriculaId = j['matricula_id'] as String,
        grupoId = j['grupo_id'] as String,
        grupo = j['grupo'] as String,
        turno = j['turno'] as String?,
        periodoId = j['periodo_id'] as String,
        periodo = j['periodo'] as String;
}

class AlumnoGestor {
  final String id, nombre, email, acceso;
  final String? codigo, vence;
  final bool cuentaCreada;
  final MatriculaActual? matricula;
  AlumnoGestor.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        codigo = j['codigo'] as String?,
        nombre = j['nombre'] as String,
        email = j['email'] as String,
        acceso = j['acceso'] as String,
        vence = j['vence'] as String?,
        cuentaCreada = j['cuenta_creada'] as bool,
        matricula = j['matricula'] == null ? null : MatriculaActual.fromJson(j['matricula'] as Map<String, dynamic>);
}

/// Filtros del gestor de alumnos.
class FiltrosAlumnos {
  final String texto;
  final String? periodo, grupo, curso, acceso;
  final bool sinGrupo;
  const FiltrosAlumnos({this.texto = '', this.periodo, this.grupo, this.curso, this.acceso, this.sinGrupo = false});
  Map<String, String> get consulta => {
        if (texto.trim().isNotEmpty) 'texto': texto.trim(),
        'periodo': ?periodo,
        'grupo': ?grupo,
        'curso': ?curso,
        'acceso': ?acceso,
        if (sinGrupo) 'sin_grupo': 'true',
      };
}

class EventoCalendario {
  final String fecha, inicio, fin, cursoId, curso, grupo;
  final String? turno, lugar;
  final List<String> docentes;
  EventoCalendario.fromJson(Map<String, dynamic> j)
      : fecha = j['fecha'] as String,
        inicio = j['inicio'] as String,
        fin = j['fin'] as String,
        cursoId = j['curso_id'] as String,
        curso = j['curso'] as String,
        grupo = j['grupo'] as String,
        turno = j['turno'] as String?,
        lugar = j['lugar'] as String?,
        docentes = (j['docentes'] as List).cast<String>();
}

class MiGrupo {
  final String periodo, inicio, fin, grupo;
  final String? turno;
  MiGrupo.fromJson(Map<String, dynamic> j)
      : periodo = j['periodo'] as String,
        inicio = j['inicio'] as String,
        fin = j['fin'] as String,
        grupo = j['grupo'] as String,
        turno = j['turno'] as String?;
}

/// "2027-01-05" de una fecha (sin hora).
String isoFecha(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
