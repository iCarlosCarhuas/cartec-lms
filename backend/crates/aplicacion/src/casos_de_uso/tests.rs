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
use dominio::ids::{MaterialId, ModuloId, TenantId};
use dominio::materiales::*;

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
            curso: ResumenCurso {
                id: curso,
                titulo: "Física".into(),
                descripcion: String::new(),
                categoria: None,
                estado: EstadoCurso::Borrador,
            },
            modulos: vec![Modulo {
                id: ModuloId(Uuid::new_v4()),
                titulo: "M1".into(),
                orden: 1,
                lecciones: (0..self.lecciones)
                    .map(|i| Leccion {
                        id: LeccionId(Uuid::from_u128(i as u128)),
                        titulo: format!("L{i}"),
                        tipo: TipoLeccion::Texto,
                        duracion_min: None,
                        orden: i as i16 + 1,
                    })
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
        Ok(ContenidoLeccion { cuerpo: "#".into(), video: None, recurso_clave: None })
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
            materiales: Arc::new(FalsosMateriales::new(reg.clone())),
            almacen: Arc::new(FalsoAlmacen::new(reg.clone())),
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
    let r = lms.rendir(&ctx(), EvaluacionId(Uuid::nil()), vec![(Uuid::from_u128(1), vec![Uuid::from_u128(11)])]).await.unwrap();
    assert!(r.aprobado && r.certificado.is_some());
    assert_eq!(reg.vistas(), vec!["enviar:1", "aviso:A1B2-C3D4-E5F6-0718"]);
}

#[tokio::test]
async fn verificar_rechaza_codigos_malformados_sin_consultar() {
    let (lms, _) = lms(true, 1, false);
    assert!(matches!(lms.verificar_certificado("hola").await.unwrap_err(), ErrorDominio::Validacion(_)));
    assert_eq!(lms.verificar_certificado("A1B2-C3D4-E5F6-0718").await.unwrap_err(), ErrorDominio::NoEncontrado("certificado"));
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
        Ok(MiContexto {
            tenant: TenantId(Uuid::nil()),
            institucion: "CARTEC".into(),
            nombre: Some("Ana".into()),
            roles: self.roles.clone(),
        })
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
        self.reg.anotar(format!("crear_leccion:{}", n.video.as_ref().map(|v| v.to_string()).unwrap_or_default()));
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
async fn leccion_guarda_solo_proveedor_e_id_del_video() {
    let (l, reg) = lms_con_roles(vec![Rol::Docente]);
    l.crear_leccion(
        &ctx(),
        ModuloId(Uuid::nil()),
        "Caída libre",
        "video",
        Some(8),
        "",
        Some("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=30s"),
    )
    .await
    .unwrap();
    assert!(reg.vistas().contains(&"crear_leccion:youtube:dQw4w9WgXcQ".to_string()));
}

#[tokio::test]
async fn evaluacion_sin_correcta_no_llega_a_la_base() {
    let (l, reg) = lms_con_roles(vec![Rol::Docente]);
    let p = PreguntaEntrada { enunciado: "¿2 + 2?".into(), puntaje: None, opciones: vec![("4".into(), false), ("5".into(), false)] };
    assert!(l.crear_evaluacion(&ctx(), CursoId(Uuid::nil()), "Examen", None, 60.0, 3, vec![p]).await.is_err());
    assert!(reg.vistas().is_empty());
}

// ---------------------------- Materiales ------------------------------

const U: &str = "00000000-0000-0000-0000-000000000001";

struct FalsosMateriales {
    reg: Arc<Registro>,
    tamano: Mutex<u64>,
    estado: Mutex<EstadoMaterial>,
    categoria: Mutex<Categoria>,
}
impl FalsosMateriales {
    fn new(reg: Arc<Registro>) -> Self {
        Self { reg, tamano: Mutex::new(0), estado: Mutex::new(EstadoMaterial::Pendiente), categoria: Mutex::new(Categoria::Documento) }
    }
    fn clave() -> ClaveObjeto {
        ClaveObjeto::parse(&format!("t/{U}/c/{U}/{U}.mp4")).unwrap()
    }
}

#[async_trait]
impl RepositorioMateriales for FalsosMateriales {
    async fn registrar(&self, _: &Contexto, _: CursoId, _: Option<LeccionId>, n: &NuevoMaterial) -> Resultado<MaterialRegistrado> {
        self.reg.anotar(format!("registrar:{}", n.tamano_bytes));
        *self.tamano.lock().unwrap() = n.tamano_bytes;
        *self.categoria.lock().unwrap() = n.categoria;
        Ok(MaterialRegistrado { id: MaterialId(Uuid::nil()), clave: Self::clave() })
    }
    async fn de_curso(&self, _: &Contexto, _: CursoId) -> Resultado<Vec<Material>> {
        Ok(vec![])
    }
    async fn uno(&self, _: &Contexto, id: MaterialId) -> Resultado<Material> {
        Ok(Material {
            id,
            curso: CursoId(Uuid::nil()),
            leccion: None,
            titulo: "Clase".into(),
            nombre_archivo: "clase.mp4".into(),
            tipo_mime: "video/mp4".into(),
            categoria: *self.categoria.lock().unwrap(),
            tamano_bytes: *self.tamano.lock().unwrap(),
            estado: *self.estado.lock().unwrap(),
            clave: Self::clave(),
        })
    }
    async fn marcar_subido(&self, _: &Contexto, _: MaterialId, real: u64, _: &str) -> Resultado<EstadoMaterial> {
        let e = if real == *self.tamano.lock().unwrap() { EstadoMaterial::Listo } else { EstadoMaterial::Error };
        *self.estado.lock().unwrap() = e;
        self.reg.anotar(format!("marcar:{}", e.como_texto()));
        Ok(e)
    }
    async fn eliminar(&self, _: &Contexto, _: MaterialId) -> Resultado<ClaveObjeto> {
        self.reg.anotar("eliminar_fila");
        Ok(Self::clave())
    }
}

struct FalsoAlmacen {
    reg: Arc<Registro>,
    tamano_real: Mutex<Option<u64>>,
}
impl FalsoAlmacen {
    fn new(reg: Arc<Registro>) -> Self {
        Self { reg, tamano_real: Mutex::new(None) }
    }
}

#[async_trait]
impl AlmacenArchivos for FalsoAlmacen {
    async fn url_subida(&self, c: &ClaveObjeto, _: &str, _: u64, _: u64) -> Resultado<String> {
        self.reg.anotar("url_subida");
        Ok(format!("https://s3.test/{c}?firma"))
    }
    async fn iniciar_partes(&self, _: &ClaveObjeto, _: &str) -> Resultado<String> {
        self.reg.anotar("iniciar_partes");
        Ok("UP1".into())
    }
    async fn urls_partes(&self, _: &ClaveObjeto, _: &str, n: &[u32], _: u64) -> Resultado<Vec<(u32, String)>> {
        Ok(n.iter().map(|i| (*i, format!("https://s3.test/parte/{i}"))).collect())
    }
    async fn completar_partes(&self, _: &ClaveObjeto, _: &str, p: &[ParteSubida]) -> Resultado<()> {
        self.reg.anotar(format!("completar:{}", p.len()));
        Ok(())
    }
    async fn abortar_partes(&self, _: &ClaveObjeto, _: &str) -> Resultado<()> {
        Ok(())
    }
    async fn info(&self, _: &ClaveObjeto) -> Resultado<Option<InfoObjeto>> {
        Ok(self.tamano_real.lock().unwrap().map(|t| InfoObjeto { tamano_bytes: t, tipo_mime: "video/mp4".into() }))
    }
    async fn url_descarga(&self, _: &ClaveObjeto, vida: u64) -> Resultado<String> {
        Ok(format!("https://cdn.test/x?Expires={vida}"))
    }
    async fn eliminar(&self, _: &ClaveObjeto) -> Resultado<()> {
        self.reg.anotar("eliminar_objeto");
        Ok(())
    }
}

fn lms_materiales() -> (Lms, Arc<Registro>, Arc<FalsoAlmacen>) {
    let (mut l, reg) = lms(true, 1, false);
    let a = Arc::new(FalsoAlmacen::new(reg.clone()));
    l.almacen = a.clone();
    (l, reg, a)
}

#[tokio::test]
async fn pdf_chico_se_sube_de_una_vez() {
    let (l, reg, _) = lms_materiales();
    let (_, plan) = l.preparar_subida(&ctx(), CursoId(Uuid::nil()), None, "Guía", "guia.pdf", "application/pdf", 2 * MIB).await.unwrap();
    assert!(matches!(plan, PlanSubida::Simple { .. }));
    assert_eq!(reg.vistas()[0], format!("registrar:{}", 2 * MIB), "primero la base, después S3");
}

#[tokio::test]
async fn video_grande_va_en_partes_y_se_comprueba_al_final() {
    let (l, reg, almacen) = lms_materiales();
    let tam = 100 * MIB;
    let (id, plan) = l.preparar_subida(&ctx(), CursoId(Uuid::nil()), None, "Clase 1", "clase.mp4", "video/mp4", tam).await.unwrap();
    let PlanSubida::Multiparte { total_partes, urls, .. } = plan else { panic!("debía ser en partes") };
    assert_eq!(total_partes, 7);
    assert_eq!(urls.len(), 7);

    // Faltan partes: no se completa.
    let partes: Vec<ParteSubida> = (1..=6).map(|n| ParteSubida::parse(n, "\"abc\"").unwrap()).collect();
    assert_eq!(l.completar_subida(&ctx(), id, Some("UP1"), partes).await, Err(ErrorDominio::Regla(ReglaIncumplida::SubidaIncompleta)));

    // Todas las partes, pero S3 dice otro tamaño: se borra y es error.
    *almacen.tamano_real.lock().unwrap() = Some(tam - 1);
    let partes: Vec<ParteSubida> = (1..=7).rev().map(|n| ParteSubida::parse(n, "\"abc\"").unwrap()).collect();
    assert!(l.completar_subida(&ctx(), id, Some("UP1"), partes).await.is_err());
    assert!(reg.vistas().contains(&"eliminar_objeto".to_string()));
}

#[tokio::test]
async fn subida_correcta_queda_lista_y_da_enlace_largo_para_video() {
    let (l, _, almacen) = lms_materiales();
    let tam = 10 * MIB;
    let (id, _) = l.preparar_subida(&ctx(), CursoId(Uuid::nil()), None, "Clase corta", "c.mp4", "video/mp4", tam).await.unwrap();
    *almacen.tamano_real.lock().unwrap() = Some(tam);
    assert_eq!(l.completar_subida(&ctx(), id, None, vec![]).await, Ok(EstadoMaterial::Listo));
    let e = l.enlace_material(&ctx(), id).await.unwrap();
    assert_eq!(e.expira_en_seg, 4 * 3600);
    // Ya no está pendiente: no se puede "completar" otra vez.
    assert!(matches!(l.completar_subida(&ctx(), id, None, vec![]).await, Err(ErrorDominio::Conflicto(_))));
}

#[tokio::test]
async fn tipo_no_permitido_ni_llega_a_la_base() {
    let (l, reg, _) = lms_materiales();
    let r = l.preparar_subida(&ctx(), CursoId(Uuid::nil()), None, "Script", "x.html", "text/html", 10).await;
    assert_eq!(r, Err(ErrorDominio::Regla(ReglaIncumplida::ArchivoNoPermitido)));
    assert!(reg.vistas().is_empty());
}
