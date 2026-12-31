//! Pruebas de los casos de uso con adaptadores FALSOS en memoria.
//! Esta es la gran ventaja de la arquitectura hexagonal: probamos las
//! reglas sin red, sin AWS y sin base de datos.

use std::sync::{Arc, Mutex};

use async_trait::async_trait;
use uuid::Uuid;

use super::*;
use crate::gestion::PreguntaEntrada;
use dominio::catalogo::{EstadoCurso, Leccion, Modulo, TipoLeccion};
use dominio::evaluacion::{OpcionParaRendir, PreguntaParaRendir};
use dominio::gestion::{CursoGestionado, MiContexto, Miembro, NotaAlumno, NuevaEvaluacion, NuevaLeccion, NuevoModulo, Rol, UsuarioId};
use dominio::ids::{ModuloId, TenantId};

#[derive(Default)]
struct Registro {
    llamadas: Mutex<Vec<String>>,
}
impl Registro {
    fn anotar(&self, s: impl Into<String>) {
        self.llamadas.lock().unwrap().push(s.into());
    }
    fn vistas(&self) -> Vec<String> {
        self.llamadas.lock().unwrap().clone()
    }
}

struct Falso {
    reg: Arc<Registro>,
    registro_abierto: bool,
    lecciones: usize,
    certifica: bool,
}

fn token() -> TokenAcceso {
    TokenAcceso::parse("jwt.de.prueba").unwrap()
}

#[async_trait]
impl ProveedorIdentidad for Falso {
    async fn registrar(&self, c: &Credenciales, _n: &NombrePersona) -> Resultado<Sesion> {
        self.reg.anotar(format!("registrar:{}", c.email.as_str()));
        Ok(Sesion { sesion: TokenSesion::parse("s=1").unwrap(), acceso: token(), acceso_expira_en_seg: 840 })
    }
    async fn ingresar(&self, _c: &Credenciales) -> Resultado<Sesion> {
        self.reg.anotar("ingresar");
        Err(ErrorDominio::CredencialesInvalidas)
    }
    async fn renovar(&self, _s: &TokenSesion) -> Resultado<TokenAcceso> {
        Ok(token())
    }
    async fn salir(&self, _s: &TokenSesion) -> Resultado<()> {
        Ok(())
    }
}

#[async_trait]
impl RepositorioCatalogo for Falso {
    async fn institucion(&self, slug: &Slug) -> Resultado<Institucion> {
        Ok(Institucion {
            id: TenantId(Uuid::nil()),
            slug: slug.clone(),
            nombre: "Academia CARTEC".into(),
            registro_abierto: self.registro_abierto,
        })
    }
    async fn cursos_publicados(&self, _c: &Contexto, _t: TenantId, b: Option<&TerminoBusqueda>) -> Resultado<Vec<ResumenCurso>> {
        self.reg.anotar(format!("buscar:{}", b.map(|b| b.as_str()).unwrap_or("")));
        Ok(vec![])
    }
    async fn estructura(&self, _c: &Contexto, curso: CursoId) -> Resultado<EstructuraCurso> {
        Ok(EstructuraCurso {
            curso: ResumenCurso { id: curso, titulo: "Física".into(), descripcion: String::new(), categoria: None, estado: EstadoCurso::Borrador },
            modulos: vec![Modulo {
                id: ModuloId(Uuid::new_v4()),
                titulo: "M1".into(),
                orden: 1,
                lecciones: (0..self.lecciones)
                    .map(|i| Leccion { id: LeccionId(Uuid::from_u128(i as u128)), titulo: format!("L{i}"), tipo: TipoLeccion::Texto, duracion_min: None, orden: i as i16 + 1 })
                    .collect(),
            }],
        })
    }
    async fn vista_personal(&self, _c: &Contexto, _curso: CursoId) -> Resultado<VistaPersonal> {
        Ok(VistaPersonal { inscrito: true, lecciones_completadas: vec![LeccionId(Uuid::from_u128(0))], evaluaciones: vec![] })
    }
    async fn crear_curso(&self, _c: &Contexto, _t: TenantId, n: &NuevoCurso) -> Resultado<CursoId> {
        self.reg.anotar(format!("crear:{}", n.titulo));
        Ok(CursoId(Uuid::new_v4()))
    }
    async fn publicar(&self, _c: &Contexto, _curso: CursoId) -> Resultado<()> {
        self.reg.anotar("publicar");
        Ok(())
    }
    async fn estadisticas(&self, _s: &Slug) -> Resultado<EstadisticasPublicas> {
        Ok(EstadisticasPublicas { cursos_activos: 3, alumnos: 0, certificados: 0, tasa_aprobacion: 0.0 })
    }
    async fn reporte(&self, _c: &Contexto, _t: TenantId) -> Resultado<Vec<FilaReporte>> {
        Ok(vec![])
    }
}

#[async_trait]
impl RepositorioAprendizaje for Falso {
    async fn unirse(&self, _c: &Contexto, s: &Slug, _n: Option<&NombrePersona>) -> Resultado<TenantId> {
        self.reg.anotar(format!("unirse:{}", s.as_str()));
        Ok(TenantId(Uuid::nil()))
    }
    async fn inscribir(&self, _c: &Contexto, _curso: CursoId) -> Resultado<InscripcionId> {
        self.reg.anotar("inscribir");
        Ok(InscripcionId(Uuid::new_v4()))
    }
    async fn contenido(&self, _c: &Contexto, _l: LeccionId) -> Resultado<ContenidoLeccion> {
        Ok(ContenidoLeccion { cuerpo: "#".into(), url_video: None, recurso_clave: None })
    }
    async fn completar(&self, _c: &Contexto, _l: LeccionId) -> Resultado<bool> {
        Ok(true)
    }
    async fn mis_cursos(&self, _c: &Contexto) -> Resultado<Vec<CursoEnProgreso>> {
        Ok(vec![])
    }
}

fn evaluacion_falsa(id: EvaluacionId) -> EvaluacionParaRendir {
    EvaluacionParaRendir {
        id,
        titulo: "Final de física".into(),
        nota_aprobacion: 60.0,
        max_intentos: 3,
        es_final: true,
        preguntas: vec![PreguntaParaRendir {
            id: PreguntaId(Uuid::from_u128(1)),
            enunciado: "¿g?".into(),
            puntaje: 1.0,
            opciones: vec![OpcionParaRendir { id: OpcionId(Uuid::from_u128(11)), texto: "9,8".into() }],
        }],
    }
}

#[async_trait]
impl RepositorioEvaluaciones for Falso {
    async fn para_rendir(&self, _c: &Contexto, id: EvaluacionId) -> Resultado<EvaluacionParaRendir> {
        Ok(evaluacion_falsa(id))
    }
    async fn enviar(&self, _c: &Contexto, _id: EvaluacionId, r: &RespuestasEnviadas) -> Resultado<ResultadoIntento> {
        self.reg.anotar(format!("enviar:{}", r.items().len()));
        Ok(ResultadoIntento {
            numero: 1,
            nota: 100.0,
            aprobado: true,
            nota_aprobacion: 60.0,
            intentos_restantes: 2,
            certificado: self.certifica.then(|| CodigoCertificado::parse("A1B2-C3D4-E5F6-0718").unwrap()),
        })
    }
    async fn verificar(&self, _c: &CodigoCertificado) -> Resultado<Option<CertificadoVerificado>> {
        Ok(None)
    }
}

#[async_trait]
impl Notificador for Falso {
    async fn certificado_emitido(&self, c: &CodigoCertificado, _e: &str) -> Resultado<()> {
        self.reg.anotar(format!("aviso:{}", c.as_str()));
        Err(ErrorDominio::NoDisponible("correo caído".into())) // aunque falle, no rompe
    }
}

fn lms(registro_abierto: bool, lecciones: usize, certifica: bool) -> (Lms, Arc<Registro>) {
    let reg = Arc::new(Registro::default());
    let f = Arc::new(Falso { reg: reg.clone(), registro_abierto, lecciones, certifica });
    (
        Lms {
            identidad: f.clone(),
            catalogo: f.clone(),
            aprendizaje: f.clone(),
            evaluaciones: f.clone(),
            gestion: Arc::new(FalsoGestion { reg: reg.clone(), roles: vec![Rol::Alumno] }),
            notificador: f,
        },
        reg,
    )
}

fn ctx() -> Contexto {
    Contexto::con_token(token())
}

#[tokio::test]
async fn registro_une_a_la_institucion() {
    let (lms, reg) = lms(true, 1, false);
    lms.registrar("cartec", "Ana@Cartec.pe", "una-clave-larga", "Ana").await.unwrap();
    assert_eq!(reg.vistas(), vec!["registrar:ana@cartec.pe", "unirse:cartec"]);
}

#[tokio::test]
async fn registro_cerrado_no_crea_cuenta() {
    let (lms, reg) = lms(false, 1, false);
    let e = lms.registrar("cartec", "ana@cartec.pe", "una-clave-larga", "Ana").await.unwrap_err();
    assert_eq!(e, ErrorDominio::Regla(ReglaIncumplida::RegistroCerrado));
    assert!(reg.vistas().is_empty(), "no debe llamar a Amplify Auth");
}

#[tokio::test]
async fn ingreso_con_datos_malformados_no_revela_nada() {
    let (lms, reg) = lms(true, 1, false);
    assert_eq!(lms.ingresar("no-es-correo", "x").await.unwrap_err(), ErrorDominio::CredencialesInvalidas);
    assert!(reg.vistas().is_empty(), "ni siquiera llega al proveedor");
}

#[tokio::test]
async fn sin_token_no_hay_acciones_privadas() {
    let (lms, _) = lms(true, 1, false);
    let v = Contexto::visitante();
    assert_eq!(lms.mi_aprendizaje(&v).await.unwrap_err(), ErrorDominio::SinSesion);
    assert_eq!(lms.inscribirme(&v, "cartec", CursoId(Uuid::nil())).await.unwrap_err(), ErrorDominio::SinSesion);
}

#[tokio::test]
async fn inscribirse_se_une_primero() {
    let (lms, reg) = lms(true, 1, false);
    lms.inscribirme(&ctx(), "cartec", CursoId(Uuid::nil())).await.unwrap();
    assert_eq!(reg.vistas(), vec!["unirse:cartec", "inscribir"]);
}

#[tokio::test]
async fn no_publica_curso_vacio() {
    let (lms, reg) = lms(true, 0, false);
    let e = lms.publicar_curso(&ctx(), CursoId(Uuid::nil())).await.unwrap_err();
    assert_eq!(e, ErrorDominio::Regla(ReglaIncumplida::CursoSinLecciones));
    assert!(!reg.vistas().contains(&"publicar".to_string()));
}

#[tokio::test]
async fn detalle_calcula_avance() {
    let (lms, _) = lms(true, 4, false);
    let d = lms.detalle_curso(&ctx(), CursoId(Uuid::nil())).await.unwrap();
    assert_eq!(d.avance.unwrap().porcentaje(), 25.0);
    let d = lms.detalle_curso(&Contexto::visitante(), CursoId(Uuid::nil())).await.unwrap();
    assert!(d.avance.is_none(), "el visitante no tiene avance");
}

#[tokio::test]
async fn rendir_valida_antes_de_gastar_un_intento() {
    let (lms, reg) = lms(true, 1, true);
    let e = lms.rendir(&ctx(), EvaluacionId(Uuid::nil()), vec![]).await.unwrap_err();
    assert!(matches!(e, ErrorDominio::Validacion(_)));
    assert!(reg.vistas().is_empty(), "no se envió nada a la base");
}

#[tokio::test]
async fn rendir_y_avisar_aunque_el_aviso_falle() {
    let (lms, reg) = lms(true, 1, true);
    let r = lms
        .rendir(&ctx(), EvaluacionId(Uuid::nil()), vec![(Uuid::from_u128(1), vec![Uuid::from_u128(11)])])
        .await
        .unwrap();
    assert!(r.aprobado && r.certificado.is_some());
    assert_eq!(reg.vistas(), vec!["enviar:1", "aviso:A1B2-C3D4-E5F6-0718"]);
}

#[tokio::test]
async fn verificar_rechaza_codigos_malformados_sin_consultar() {
    let (lms, _) = lms(true, 1, false);
    assert!(matches!(lms.verificar_certificado("hola").await.unwrap_err(), ErrorDominio::Validacion(_)));
    assert_eq!(
        lms.verificar_certificado("A1B2-C3D4-E5F6-0718").await.unwrap_err(),
        ErrorDominio::NoEncontrado("certificado")
    );
}

// ---------------------------- Gestión ---------------------------------

struct FalsoGestion {
    reg: Arc<Registro>,
    roles: Vec<Rol>,
}

#[async_trait]
impl RepositorioGestion for FalsoGestion {
    async fn mi_contexto(&self, _ctx: &Contexto, _slug: &Slug) -> Resultado<MiContexto> {
        self.reg.anotar("mi_contexto");
        Ok(MiContexto { tenant: TenantId(Uuid::nil()), institucion: "CARTEC".into(), nombre: Some("Ana".into()), roles: self.roles.clone() })
    }
    async fn cursos_gestionados(&self, _ctx: &Contexto, _t: TenantId) -> Resultado<Vec<CursoGestionado>> {
        self.reg.anotar("cursos_gestionados");
        Ok(vec![])
    }
    async fn crear_modulo(&self, _ctx: &Contexto, _c: CursoId, n: &NuevoModulo) -> Resultado<ModuloId> {
        self.reg.anotar(format!("crear_modulo:{}", n.titulo));
        Ok(ModuloId(Uuid::nil()))
    }
    async fn eliminar_modulo(&self, _ctx: &Contexto, _m: ModuloId) -> Resultado<()> {
        Ok(())
    }
    async fn crear_leccion(&self, _ctx: &Contexto, _m: ModuloId, n: &NuevaLeccion) -> Resultado<LeccionId> {
        self.reg.anotar(format!("crear_leccion:{}", n.url_video.clone().unwrap_or_default()));
        Ok(LeccionId(Uuid::nil()))
    }
    async fn eliminar_leccion(&self, _ctx: &Contexto, _l: LeccionId) -> Resultado<()> {
        Ok(())
    }
    async fn crear_evaluacion(&self, _ctx: &Contexto, _c: CursoId, n: &NuevaEvaluacion) -> Resultado<EvaluacionId> {
        self.reg.anotar(format!("crear_evaluacion:{}", n.preguntas.len()));
        Ok(EvaluacionId(Uuid::nil()))
    }
    async fn notas(&self, _ctx: &Contexto, _c: CursoId) -> Resultado<Vec<NotaAlumno>> {
        Ok(vec![])
    }
    async fn miembros(&self, _ctx: &Contexto, _t: TenantId) -> Resultado<Vec<Miembro>> {
        Ok(vec![])
    }
    async fn asignar_rol(&self, _ctx: &Contexto, _t: TenantId, u: &UsuarioId, r: Rol) -> Resultado<()> {
        self.reg.anotar(format!("asignar:{u}:{}", r.como_texto()));
        Ok(())
    }
    async fn quitar_rol(&self, _ctx: &Contexto, _t: TenantId, _u: &UsuarioId, _r: Rol) -> Resultado<()> {
        Ok(())
    }
}

fn lms_con_roles(roles: Vec<Rol>) -> (Lms, Arc<Registro>) {
    let (mut l, reg) = lms(true, 1, false);
    l.gestion = Arc::new(FalsoGestion { reg: reg.clone(), roles });
    (l, reg)
}

#[tokio::test]
async fn panel_docente_no_consulta_cursos_si_no_ensena() {
    let (l, reg) = lms_con_roles(vec![Rol::Alumno]);
    let panel = l.panel_docente(&ctx(), "cartec").await.unwrap();
    assert!(panel.cursos.is_empty());
    assert!(!reg.vistas().contains(&"cursos_gestionados".to_string()));

    let (l, reg) = lms_con_roles(vec![Rol::Docente]);
    l.panel_docente(&ctx(), "cartec").await.unwrap();
    assert!(reg.vistas().contains(&"cursos_gestionados".to_string()));
}

#[tokio::test]
async fn gestion_exige_sesion_y_valida_antes_de_ir_a_la_red() {
    let (l, reg) = lms_con_roles(vec![Rol::Admin]);
    assert_eq!(l.crear_modulo(&Contexto::visitante(), CursoId(Uuid::nil()), "Módulo").await, Err(ErrorDominio::SinSesion));
    assert!(l.asignar_rol(&ctx(), "cartec", "alumno-a", "superusuario").await.is_err());
    assert!(l.asignar_rol(&ctx(), "cartec", "../etc", "docente").await.is_err());
    assert!(reg.vistas().is_empty(), "nada llegó al repositorio");

    l.asignar_rol(&ctx(), "cartec", "alumno-a", "docente").await.unwrap();
    assert!(reg.vistas().contains(&"asignar:alumno-a:docente".to_string()));
}

#[tokio::test]
async fn leccion_normaliza_el_enlace_de_youtube() {
    let (l, reg) = lms_con_roles(vec![Rol::Docente]);
    l.crear_leccion(&ctx(), ModuloId(Uuid::nil()), "Caída libre", "video", Some(8), "", Some("https://www.youtube.com/watch?v=abc123"))
        .await
        .unwrap();
    assert!(reg.vistas().contains(&"crear_leccion:https://www.youtube.com/embed/abc123".to_string()));
}

#[tokio::test]
async fn evaluacion_sin_correcta_no_llega_a_la_base() {
    let (l, reg) = lms_con_roles(vec![Rol::Docente]);
    let p = PreguntaEntrada { enunciado: "¿2 + 2?".into(), puntaje: None, opciones: vec![("4".into(), false), ("5".into(), false)] };
    assert!(l.crear_evaluacion(&ctx(), CursoId(Uuid::nil()), "Examen", None, 60.0, 3, vec![p]).await.is_err());
    assert!(reg.vistas().is_empty());
}
