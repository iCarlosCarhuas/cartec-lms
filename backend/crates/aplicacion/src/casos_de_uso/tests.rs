//! Pruebas de los casos de uso con adaptadores FALSOS en memoria.
//! Esta es la gran ventaja de la arquitectura hexagonal: probamos las
//! reglas sin red, sin AWS y sin base de datos.

use std::sync::{Arc, Mutex};

use async_trait::async_trait;
use uuid::Uuid;

use super::*;
use crate::gestion::PreguntaEntrada;
use crate::PeriodoEntrada;
use dominio::acceso::*;
use dominio::catalogo::{EstadoCurso, Leccion, Modulo, TipoLeccion};
use dominio::evaluacion::{OpcionParaRendir, PreguntaParaRendir};
use dominio::gestion::{CursoGestionado, MiContexto, Miembro, NotaAlumno, NuevaEvaluacion, NuevaLeccion, NuevoModulo, Rol, UsuarioId};
use dominio::ids::{AutorizadoId, PlanId};
use dominio::ids::{MaterialId, ModuloId, TenantId};
use dominio::materiales::*;
use dominio::ReglaIncumplida;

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

fn sesion_falsa() -> Sesion {
    Sesion {
        sesion: TokenSesion::parse("s=1").unwrap(),
        acceso: token(),
        acceso_expira_en_seg: 840,
        nombre: Some(NombrePersona::parse("Ana Pérez").unwrap()),
    }
}

#[async_trait]
impl ProveedorIdentidad for Falso {
    async fn registrar(&self, c: &Credenciales, _n: &NombrePersona) -> Resultado<dominio::identidad::Registro> {
        self.reg.anotar(format!("registrar:{}", c.email.as_str()));
        // "verifica..." simula Auth con verificación de correo encendida.
        if c.email.as_str().starts_with("verifica") {
            return Ok(dominio::identidad::Registro::VerificarCorreo);
        }
        Ok(dominio::identidad::Registro::ConSesion(sesion_falsa()))
    }
    async fn ingresar(&self, c: &Credenciales) -> Resultado<dominio::identidad::Ingreso> {
        self.reg.anotar("ingresar");
        if c.email.as_str().starts_with("ok") || c.email.as_str().starts_with("pendiente") {
            return Ok(dominio::identidad::Ingreso::Listo(sesion_falsa()));
        }
        if c.email.as_str().starts_with("dosfa") {
            return Ok(dominio::identidad::Ingreso::SegundoPaso(dominio::identidad::TokenDesafio::parse("tf=1").unwrap()));
        }
        // Contraseña correcta pero correo sin verificar.
        if c.contrasena.revelar() == "clave-correcta" {
            return Err(ErrorDominio::Regla(ReglaIncumplida::CorreoSinVerificar));
        }
        Err(ErrorDominio::CredencialesInvalidas)
    }
    async fn reenviar_verificacion(&self, e: &Email) -> Resultado<()> {
        self.reg.anotar(format!("reenviar:{}", e.as_str()));
        Ok(())
    }
    async fn pedir_restablecer(&self, e: &Email) -> Resultado<()> {
        self.reg.anotar(format!("olvide:{}", e.as_str()));
        Ok(())
    }
    async fn restablecer(&self, _t: &TokenRestablecer, _n: &Contrasena) -> Resultado<()> {
        self.reg.anotar("restablecer");
        Ok(())
    }
    async fn segundo_paso(&self, _d: &dominio::identidad::TokenDesafio, c: &dominio::identidad::CodigoSegundoPaso) -> Resultado<Sesion> {
        self.reg.anotar("segundo_paso");
        if c.revelar() == "123456" {
            Ok(sesion_falsa())
        } else {
            Err(ErrorDominio::Regla(ReglaIncumplida::CodigoIncorrecto))
        }
    }
    async fn activar_doble_factor(&self, _s: &TokenSesion, _c: &Contrasena) -> Resultado<dominio::identidad::ActivacionDobleFactor> {
        self.reg.anotar("activar_2fa");
        Ok(dominio::identidad::ActivacionDobleFactor { uri_totp: "otpauth://totp/x?secret=ABC".into(), codigos_respaldo: vec![] })
    }
    async fn confirmar_doble_factor(&self, _s: &TokenSesion, _c: &dominio::identidad::CodigoSegundoPaso) -> Resultado<Option<Sesion>> {
        Ok(Some(sesion_falsa()))
    }
    async fn uri_doble_factor(&self, _s: &TokenSesion, _c: &Contrasena) -> Resultado<String> {
        Ok("otpauth://totp/x?secret=ABC".into())
    }
    async fn nuevos_codigos_respaldo(&self, _s: &TokenSesion, _c: &Contrasena) -> Resultado<Vec<String>> {
        Ok(vec!["a".into()])
    }
    async fn renovar(&self, _s: &TokenSesion) -> Resultado<TokenAcceso> {
        Ok(token())
    }
    async fn salir(&self, _s: &TokenSesion) -> Resultado<()> {
        self.reg.anotar("salir");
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
                equipo: Default::default(),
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

#[async_trait]
impl RepositorioAcceso for Falso {
    async fn correo_autorizado(&self, _s: &Slug, e: &Email) -> Resultado<bool> {
        self.reg.anotar(format!("autorizado?:{}", e.as_str()));
        Ok(!e.as_str().starts_with("intruso"))
    }
    async fn activar_acceso(&self, _c: &Contexto, s: &Slug, n: Option<&NombrePersona>) -> Resultado<EstadoAcceso> {
        self.reg.anotar(format!("acceso:{}{}", s.as_str(), n.map(|n| format!(":{}", n.as_str())).unwrap_or_default()));
        Ok(if self.registro_abierto { EstadoAcceso::Activo { vence: None } } else { EstadoAcceso::NoAutorizado })
    }
    async fn autorizados(&self, _c: &Contexto, _t: TenantId) -> Resultado<Vec<Autorizado>> {
        Ok(vec![])
    }
    async fn autorizar(
        &self,
        _c: &Contexto,
        _t: TenantId,
        e: &Email,
        n: &NombrePersona,
        p: &Periodo,
    ) -> Resultado<(AutorizadoId, PeriodoDado)> {
        self.reg.anotar(format!(
            "autorizar:{}:{}:{}",
            e.as_str(),
            n.as_str(),
            p.pago.as_ref().map(|p| p.metodo.como_texto()).unwrap_or("sin_pago")
        ));
        Ok((
            AutorizadoId(Uuid::nil()),
            PeriodoDado { inicio: Fecha::parse("2027-01-01").unwrap(), vence: Fecha::parse("2027-01-30").unwrap() },
        ))
    }
    async fn renovar(&self, _c: &Contexto, _a: AutorizadoId, _p: &Periodo) -> Resultado<PeriodoDado> {
        self.reg.anotar("renovar");
        Ok(PeriodoDado { inicio: Fecha::parse("2027-01-31").unwrap(), vence: Fecha::parse("2027-03-01").unwrap() })
    }
    async fn revocar(&self, _c: &Contexto, _a: AutorizadoId, m: Option<&str>) -> Resultado<()> {
        self.reg.anotar(format!("revocar:{}", m.unwrap_or("-")));
        Ok(())
    }
    async fn restaurar(&self, _c: &Contexto, _a: AutorizadoId) -> Resultado<()> {
        self.reg.anotar("restaurar");
        Ok(())
    }
    async fn editar(&self, _c: &Contexto, _a: AutorizadoId, n: &NombrePersona, e: &Email) -> Resultado<()> {
        self.reg.anotar(format!("editar:{}:{}", n.as_str(), e.as_str()));
        Ok(())
    }
    async fn pagos(&self, _c: &Contexto, _t: TenantId, _a: Option<AutorizadoId>) -> Resultado<Vec<PagoRegistrado>> {
        Ok(vec![])
    }
    async fn perfil_alumno(&self, _c: &Contexto, a: AutorizadoId) -> Resultado<dominio::acceso::PerfilAlumno> {
        self.reg.anotar("perfil");
        Ok(dominio::acceso::PerfilAlumno {
            id: a,
            codigo: "CAR-2027-0001".into(),
            email: "ana@cartec.pe".into(),
            nombre: "Ana".into(),
            cuenta_creada: true,
            alta: "2027-01-01".into(),
            revocado_en: None,
            motivo_revocacion: None,
            periodos: vec![],
            cursos: vec![],
            aperturas_30_dias: 0,
            ultima_apertura: None,
        })
    }
    async fn planes(&self, _c: &Contexto, _t: TenantId) -> Resultado<Vec<Plan>> {
        Ok(vec![])
    }
    async fn crear_plan(&self, _c: &Contexto, _t: TenantId, p: &NuevoPlan) -> Resultado<PlanId> {
        self.reg.anotar(format!("plan:{}", p.nombre));
        Ok(PlanId(Uuid::nil()))
    }
    async fn activar_plan(&self, _c: &Contexto, _p: PlanId, a: bool) -> Resultado<()> {
        self.reg.anotar(format!("activar:{a}"));
        Ok(())
    }
    async fn dar_rol_por_correo(&self, _c: &Contexto, _t: TenantId, e: &Email, r: Rol) -> Resultado<bool> {
        self.reg.anotar(format!("rol:{}:{}", e.as_str(), r.como_texto()));
        Ok(true)
    }
    async fn permitir_intento(&self, clave: &str, _max: u32, _s: u32) -> Resultado<bool> {
        // "bot" en la clave simula que ya pasó el límite.
        Ok(!clave.contains("bot"))
    }
}

fn lms(registro_abierto: bool, lecciones: usize, certifica: bool) -> (Lms, Arc<Registro>) {
    let reg = Arc::new(Registro::default());
    let f = Arc::new(Falso { reg: reg.clone(), registro_abierto, lecciones, certifica });
    (
        Lms {
            identidad: f.clone(),
            acceso: f.clone(),
            catalogo: f.clone(),
            aprendizaje: f.clone(),
            evaluaciones: f.clone(),
            gestion: Arc::new(FalsoGestion { reg: reg.clone(), roles: vec![Rol::Alumno] }),
            materiales: Arc::new(FalsosMateriales::new(reg.clone())),
            almacen: Arc::new(FalsoAlmacen::new(reg.clone())),
            notificador: f,
            ejercicios: Arc::new(FalsosEjercicios { reg: reg.clone(), cupo: Mutex::new(0) }),
            generador: Arc::new(crate::puertos::GeneradorApagado),
            cursos: Arc::new(FalsosCursos(reg.clone())),
            pedidos: Arc::new(FalsosPedidos(reg.clone())),
            matricula: Arc::new(FalsaMatricula(reg.clone())),
            cuenta: Arc::new(FalsaCuenta(reg.clone())),
        },
        reg,
    )
}

fn ctx() -> Contexto {
    Contexto::con_token(token())
}

#[tokio::test]
async fn registro_sin_verificacion_deja_la_solicitud() {
    let (lms, reg) = lms(true, 1, false);
    lms.registrar("cartec", "Ana@Cartec.pe", "una-clave-larga", "Ana", None).await.unwrap();
    assert_eq!(reg.vistas(), vec!["autorizado?:ana@cartec.pe", "registrar:ana@cartec.pe", "acceso:cartec:Ana Pérez"]);
}

#[tokio::test]
async fn registro_con_verificacion_no_une_todavia() {
    let (lms, reg) = lms(true, 1, false);
    let r = lms.registrar("cartec", "verifica@cartec.pe", "una-clave-larga", "Ana", None).await.unwrap();
    assert!(matches!(r, dominio::identidad::Registro::VerificarCorreo));
    assert_eq!(reg.vistas(), vec!["autorizado?:verifica@cartec.pe", "registrar:verifica@cartec.pe"], "sin sesión todavía no activa");
}

#[tokio::test]
async fn el_primer_ingreso_completa_la_union_con_el_nombre_de_auth() {
    let (lms, reg) = lms(true, 1, false);
    lms.ingresar("ok@cartec.pe", "una-clave-larga", Some("cartec"), None).await.unwrap();
    assert_eq!(reg.vistas(), vec!["ingresar", "acceso:cartec:Ana Pérez"]);
}

#[tokio::test]
async fn ingresar_sin_institucion_no_pide_acceso() {
    let (abierta, reg) = lms(true, 1, false);
    abierta.ingresar("ok@cartec.pe", "una-clave-larga", None, None).await.unwrap();
    assert_eq!(reg.vistas(), vec!["ingresar"]);
}

/// Sin autorización: no queda ninguna sesión abierta, y el error explica
/// qué pasa y qué hacer.
#[tokio::test]
async fn no_autorizado_no_entra_y_se_cierra_la_sesion() {
    let (lms, reg) = lms(false, 1, false);
    let e = lms.ingresar("ok@cartec.pe", "una-clave-larga", Some("cartec"), None).await.unwrap_err();
    assert!(matches!(e, ErrorDominio::AccesoRestringido { codigo: "ACCESO_NO_AUTORIZADO", .. }), "{e:?}");
    assert_eq!(reg.vistas(), vec!["ingresar", "acceso:cartec:Ana Pérez", "salir"]);
}

#[tokio::test]
async fn dashboard_valida_antes_de_llamar_a_la_base() {
    let (lms, reg) = lms(true, 1, false);
    let plan = "00000000-0000-0000-0000-0000000000aa".to_string();
    let aut = "00000000-0000-0000-0000-000000000001";
    let bien = PeriodoEntrada { plan_id: plan.clone(), metodo: Some("yape".into()), monto_centimos: Some(5000), ..Default::default() };
    lms.autorizar(&ctx(), "cartec", " Carla@Correo.PE ", "Carla  Nueva", &bien).await.unwrap();
    let sin_metodo = PeriodoEntrada { plan_id: plan.clone(), monto_centimos: Some(5000), ..Default::default() };
    assert!(matches!(lms.renovar_acceso(&ctx(), aut, &sin_metodo).await.unwrap_err(), ErrorDominio::Validacion(_)));
    let fecha_mala = PeriodoEntrada { plan_id: plan.clone(), inicio: Some("31/01/2027".into()), ..Default::default() };
    assert!(matches!(lms.renovar_acceso(&ctx(), aut, &fecha_mala).await.unwrap_err(), ErrorDominio::Validacion(_)));
    assert!(lms.autorizar(&ctx(), "cartec", "no-es-correo", "Carla", &bien).await.is_err());
    let beca = PeriodoEntrada { plan_id: plan, ..Default::default() };
    lms.renovar_acceso(&ctx(), aut, &beca).await.unwrap();
    lms.revocar_acceso(&ctx(), aut, Some("  pidió   la baja ")).await.unwrap();
    assert!(lms.dar_rol_por_correo(&ctx(), "cartec", "x@y.pe", "alumno").await.is_err());
    lms.dar_rol_por_correo(&ctx(), "cartec", "X@Y.pe", "docente").await.unwrap();
    let vistas: Vec<String> = reg.vistas().into_iter().filter(|v| v != "mi_contexto").collect();
    assert_eq!(vistas, vec!["autorizar:carla@correo.pe:Carla Nueva:yape", "renovar", "revocar:pidió la baja", "rol:x@y.pe:docente"]);
}

#[tokio::test]
async fn recuperar_y_reenviar_validan_el_correo_y_el_token() {
    let (lms, reg) = lms(true, 1, false);
    lms.reenviar_verificacion("cartec", " Ana@Cartec.pe ", "clave-correcta", None).await.unwrap();
    lms.pedir_restablecer("cartec", "ana@cartec.pe", None).await.unwrap();
    assert!(matches!(lms.pedir_restablecer("cartec", "no-es-correo", None).await.unwrap_err(), ErrorDominio::Validacion(_)));
    assert_eq!(lms.restablecer("tok\r\nmalo", "una-clave-larga").await.unwrap_err(), ErrorDominio::Regla(ReglaIncumplida::EnlaceVencido));
    assert!(matches!(lms.restablecer("tok123", "corta").await.unwrap_err(), ErrorDominio::Validacion(_)));
    lms.restablecer("tok123", "una-clave-larga").await.unwrap();
    assert_eq!(
        reg.vistas(),
        vec![
            "autorizado?:ana@cartec.pe",
            "ingresar",
            "reenviar:ana@cartec.pe",
            "autorizado?:ana@cartec.pe",
            "olvide:ana@cartec.pe",
            "restablecer"
        ]
    );
}

#[tokio::test]
async fn correo_no_autorizado_no_crea_cuenta() {
    let (lms, reg) = lms(true, 1, false);
    // Misma respuesta que un correo autorizado: un bot no aprende nada.
    let r = lms.registrar("cartec", "intruso@correo.pe", "una-clave-larga", "Ana", None).await.unwrap();
    assert!(matches!(r, dominio::identidad::Registro::VerificarCorreo));
    assert_eq!(reg.vistas(), vec!["autorizado?:intruso@correo.pe"], "no debe llamar a Amplify Auth");
    // Tampoco gasta un correo al pedir reenvío o recuperar la contraseña.
    lms.pedir_restablecer("cartec", "intruso@correo.pe", Some("1.1.1.1")).await.unwrap();
    assert!(!reg.vistas().iter().any(|v| v.starts_with("reenviar") || v.starts_with("olvide")));
}

#[tokio::test]
async fn reenviar_exige_la_contrasena_y_un_correo_de_la_academia() {
    let (lms, reg) = lms(true, 1, false);
    // Sin la contraseña correcta no se manda nada (un bot no la tiene).
    let e = lms.reenviar_verificacion("cartec", "ana@cartec.pe", "adivinando", None).await.unwrap_err();
    assert_eq!(e, ErrorDominio::CredencialesInvalidas);
    // Un correo que la academia no aprobó: se corta en la base, sin Auth,
    // con la misma respuesta que una contraseña mala.
    let antes = reg.vistas().len();
    let e = lms.reenviar_verificacion("cartec", "intruso@correo.pe", "clave-correcta", None).await.unwrap_err();
    assert_eq!(e, ErrorDominio::CredencialesInvalidas);
    assert_eq!(reg.vistas()[antes..], ["autorizado?:intruso@correo.pe".to_string()], "no debe llegar a Auth");
    // Ya verificado: no hace falta ningún correo.
    let e = lms.reenviar_verificacion("cartec", "ok@cartec.pe", "una-clave-larga", None).await.unwrap_err();
    assert_eq!(e, ErrorDominio::Regla(ReglaIncumplida::CorreoYaVerificado));
    assert!(!reg.vistas().iter().any(|v| v.starts_with("reenviar")), "{:?}", reg.vistas());
}

#[tokio::test]
async fn ingreso_con_datos_malformados_no_revela_nada() {
    let (lms, reg) = lms(true, 1, false);
    assert_eq!(lms.ingresar("no-es-correo", "x", None, None).await.unwrap_err(), ErrorDominio::CredencialesInvalidas);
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
    assert_eq!(reg.vistas(), vec!["inscribir"]);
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
            acceso_vence: None,
            doble_factor: Some(true),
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
    async fn registrar(&self, _: &Contexto, _: CursoId, _: UbicacionMaterial, n: &NuevoMaterial) -> Resultado<MaterialRegistrado> {
        self.reg.anotar(format!("registrar:{}", n.tamano_bytes));
        *self.tamano.lock().unwrap() = n.tamano_bytes;
        *self.categoria.lock().unwrap() = n.categoria;
        Ok(MaterialRegistrado { id: MaterialId(Uuid::nil()), clave: Self::clave() })
    }
    async fn de_curso(&self, _: &Contexto, _: CursoId) -> Resultado<Vec<Material>> {
        Ok(vec![])
    }
    async fn uno(&self, _: &Contexto, id: MaterialId) -> Resultado<Material> {
        let categoria = *self.categoria.lock().unwrap();
        Ok(Material {
            id,
            curso: CursoId(Uuid::nil()),
            modulo: None,
            seccion: Default::default(),
            leccion: None,
            titulo: "Clase".into(),
            nombre_archivo: "clase.mp4".into(),
            tipo_mime: "video/mp4".into(),
            categoria,
            tamano_bytes: *self.tamano.lock().unwrap(),
            estado: *self.estado.lock().unwrap(),
            clave: if categoria == Categoria::Documento {
                ClaveObjeto::parse(&format!("t/{U}/c/{U}/{U}.pdf")).unwrap()
            } else {
                Self::clave()
            },
        })
    }
    async fn marcar_subido(&self, _: &Contexto, _: MaterialId, real: u64, _: &str) -> Resultado<EstadoMaterial> {
        let e = if real == *self.tamano.lock().unwrap() { EstadoMaterial::Listo } else { EstadoMaterial::Error };
        *self.estado.lock().unwrap() = e;
        self.reg.anotar(format!("marcar:{}", e.como_texto()));
        Ok(e)
    }
    async fn reubicar(&self, _: &Contexto, _: MaterialId, _: UbicacionMaterial, s: dominio::materiales::SeccionMaterial) -> Resultado<()> {
        self.reg.anotar(format!("reubicar:{}", s.como_texto()));
        Ok(())
    }
    async fn eliminar(&self, _: &Contexto, _: MaterialId) -> Resultado<ClaveObjeto> {
        self.reg.anotar("eliminar_fila");
        Ok(Self::clave())
    }
    async fn abrir(&self, _: &Contexto, _: MaterialId) -> Resultado<String> {
        self.reg.anotar("abrir");
        Ok("Ana Pérez · ana@cartec.pe".into())
    }
    async fn aperturas(&self, _: &Contexto, _: CursoId, dias: u32) -> Resultado<Vec<dominio::materiales::AperturasAlumno>> {
        self.reg.anotar(format!("aperturas:{dias}"));
        Ok(vec![])
    }
}

struct FalsoAlmacen {
    reg: Arc<Registro>,
    tamano_real: Mutex<Option<u64>>,
    /// manifest.json que "escribió" el convertidor.
    manifest: Mutex<Option<Vec<u8>>>,
}
impl FalsoAlmacen {
    fn new(reg: Arc<Registro>) -> Self {
        Self { reg, tamano_real: Mutex::new(None), manifest: Mutex::new(None) }
    }
}

#[async_trait]
impl AlmacenArchivos for FalsoAlmacen {
    async fn leer(&self, clave: &str) -> Resultado<Option<Vec<u8>>> {
        self.reg.anotar(format!("leer:{}", clave.rsplit('/').next().unwrap_or_default()));
        Ok(if clave.ends_with("manifest.json") { self.manifest.lock().unwrap().clone() } else { None })
    }
    fn url_derivado(&self, clave: &str, _v: u64) -> Resultado<String> {
        Ok(format!("https://cf/{clave}?firmado"))
    }
    fn firmar_pase(&self, texto: &str, v: u64) -> Resultado<String> {
        Ok(format!("{texto}.{v}.FIRMA"))
    }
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
    let (_, plan) = l
        .preparar_subida(
            &ctx(),
            CursoId(Uuid::nil()),
            UbicacionMaterial::Curso,
            "Guía",
            "guia.pdf",
            "application/pdf",
            2 * MIB,
            Default::default(),
        )
        .await
        .unwrap();
    assert!(matches!(plan, PlanSubida::Simple { .. }));
    assert_eq!(reg.vistas()[0], format!("registrar:{}", 2 * MIB), "primero la base, después S3");
}

#[tokio::test]
async fn video_grande_va_en_partes_y_se_comprueba_al_final() {
    let (l, reg, almacen) = lms_materiales();
    let tam = 100 * MIB;
    let (id, plan) = l
        .preparar_subida(
            &ctx(),
            CursoId(Uuid::nil()),
            UbicacionMaterial::Curso,
            "Clase 1",
            "clase.mp4",
            "video/mp4",
            tam,
            Default::default(),
        )
        .await
        .unwrap();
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
    let (l, reg, almacen) = lms_materiales();
    let tam = 10 * MIB;
    let (id, _) = l
        .preparar_subida(
            &ctx(),
            CursoId(Uuid::nil()),
            UbicacionMaterial::Curso,
            "Clase corta",
            "c.mp4",
            "video/mp4",
            tam,
            Default::default(),
        )
        .await
        .unwrap();
    *almacen.tamano_real.lock().unwrap() = Some(tam);
    assert_eq!(l.completar_subida(&ctx(), id, None, vec![]).await, Ok(EstadoMaterial::Listo));
    let e = l.enlace_material(&ctx(), id).await.unwrap();
    // Recién subido, el alumno no recibe el MP4: espera la versión HLS.
    assert_eq!(e.vista, crate::VistaMaterial::Preparando);
    assert_eq!(e.original, None, "el alumno nunca recibe el original");
    // La base registró la apertura y dio la marca de agua antes de firmar.
    assert!(e.marca_agua.contains("ana@cartec.pe"));
    assert!(reg.vistas().contains(&"abrir".to_string()), "registra la apertura");
    // Ya no está pendiente: no se puede "completar" otra vez.
    assert!(matches!(l.completar_subida(&ctx(), id, None, vec![]).await, Err(ErrorDominio::Conflicto(_))));
}

#[tokio::test]
async fn tipo_no_permitido_ni_llega_a_la_base() {
    let (l, reg, _) = lms_materiales();
    let r = l
        .preparar_subida(&ctx(), CursoId(Uuid::nil()), UbicacionMaterial::Curso, "Script", "x.html", "text/html", 10, Default::default())
        .await;
    assert_eq!(r, Err(ErrorDominio::Regla(ReglaIncumplida::ArchivoNoPermitido)));
    assert!(reg.vistas().is_empty());
}

#[tokio::test]
async fn un_bot_que_insiste_recibe_demasiados_intentos_sin_tocar_auth() {
    let (lms, reg) = lms(true, 1, false);
    let e = lms.registrar("cartec", "ana@cartec.pe", "una-clave-larga", "Ana", Some("bot-ip")).await.unwrap_err();
    assert_eq!(e, ErrorDominio::DemasiadosIntentos);
    let e = lms.ingresar("ok@cartec.pe", "una-clave-larga", Some("cartec"), Some("bot-ip")).await.unwrap_err();
    assert_eq!(e, ErrorDominio::DemasiadosIntentos);
    assert!(reg.vistas().is_empty(), "ni el registro ni Auth: {:?}", reg.vistas());
}

#[tokio::test]
async fn perfil_del_alumno_exige_sesion_y_un_id_valido() {
    let (lms, reg) = lms(true, 1, false);
    assert!(lms.perfil_alumno(&Contexto::visitante(), "00000000-0000-0000-0000-000000000000").await.is_err());
    assert!(matches!(lms.perfil_alumno(&ctx(), "no-es-id").await, Err(ErrorDominio::Validacion(_))));
    let p = lms.perfil_alumno(&ctx(), "00000000-0000-0000-0000-000000000000").await.unwrap();
    assert_eq!(p.codigo, "CAR-2027-0001");
    assert_eq!(reg.vistas().iter().filter(|v| *v == "perfil").count(), 1, "solo llega a la base con sesión e id válido");
}

#[tokio::test]
async fn con_doble_factor_el_acceso_se_revisa_recien_en_el_segundo_paso() {
    let (lms, reg) = lms(true, 1, false);
    let i = lms.ingresar("dosfa@cartec.pe", "una-clave-larga", Some("cartec"), None).await.unwrap();
    assert!(matches!(i, dominio::identidad::Ingreso::SegundoPaso(_)));
    assert!(!reg.vistas().iter().any(|v| v.starts_with("activar")), "sin sesión todavía no se activa el acceso");
    assert_eq!(
        lms.segundo_paso("tf=1", "000000", Some("cartec"), None).await.unwrap_err(),
        ErrorDominio::Regla(ReglaIncumplida::CodigoIncorrecto)
    );
    lms.segundo_paso("tf=1", "123 456", Some("cartec"), None).await.unwrap();
    assert!(
        matches!(lms.activar_doble_factor("s=1", "corta").await.unwrap_err(), ErrorDominio::CredencialesInvalidas),
        "una contraseña que no cumple ni llega a Auth"
    );
}

#[tokio::test]
async fn pdf_convertido_llega_en_mosaicos_y_video_con_pase() {
    let (l, _, almacen) = lms_materiales();
    let (id, _) = l
        .preparar_subida(
            &ctx(),
            CursoId(Uuid::nil()),
            UbicacionMaterial::Curso,
            "Guía",
            "g.pdf",
            "application/pdf",
            MIB,
            Default::default(),
        )
        .await
        .unwrap();
    *almacen.tamano_real.lock().unwrap() = Some(MIB);
    let _ = l.completar_subida(&ctx(), id, None, vec![]).await;
    let m = l.materiales.uno(&ctx(), id).await.unwrap();
    let c = m.clave.carpeta_derivados();
    *almacen.manifest.lock().unwrap() = Some(
        format!(r#"{{"estado":"listo","tipo":"paginas","paginas":[{{"ancho":1400,"alto":1980,"mosaicos":[{{"clave":"{c}pag/a.jpg","x":0,"y":0,"ancho":700,"alto":990}}]}}]}}"#)
            .into_bytes(),
    );
    let e = l.enlace_material(&ctx(), id).await.unwrap();
    let crate::VistaMaterial::Paginas(p) = e.vista else { panic!("debía dar páginas") };
    assert!(p[0].mosaicos[0].url.ends_with("pag/a.jpg?firmado"));
    assert_eq!(e.original, None);

    *almacen.manifest.lock().unwrap() = Some(br#"{"estado":"error","motivo":"PDF roto"}"#.to_vec());
    let e = l.enlace_material(&ctx(), id).await.unwrap();
    assert!(matches!(e.vista, crate::VistaMaterial::Original { .. }), "si falla, el original con marca de agua como antes");
}

// ----------------------------------------------------------------------
// Práctica y Refuerzo
// ----------------------------------------------------------------------

const ORIGINAL: &str = "11111111-1111-1111-1111-111111111111";

struct FalsosEjercicios {
    reg: Arc<Registro>,
    cupo: Mutex<u32>,
}

#[async_trait]
impl RepositorioEjercicios for FalsosEjercicios {
    async fn del_curso(&self, _: &Contexto, _: CursoId) -> Resultado<serde_json::Value> {
        Ok(serde_json::json!([{
            "id": ORIGINAL, "numero": 12, "enunciado": "Se suelta una piedra. ¿Cuánto cae en 3 s?", "nivel": "basico",
            "estado": "publicado", "clave": "C", "solucion": "h = 45 m",
            "opciones": [{"letra":"A","texto":"5 m"},{"letra":"B","texto":"20 m"},{"letra":"C","texto":"45 m"},{"letra":"D","texto":"80 m"},{"letra":"E","texto":"125 m"}]
        }]))
    }
    async fn crear(&self, _: &Contexto, _: CursoId, _: &dominio::ejercicios::NuevoEjercicio, _: Option<&str>) -> Resultado<Uuid> {
        Ok(Uuid::nil())
    }
    async fn crear_variante(&self, _: &Contexto, _: Uuid, e: &dominio::ejercicios::NuevoEjercicio, por_ia: bool) -> Resultado<Uuid> {
        self.reg.anotar(format!("variante:{}:{}", if por_ia { "ia" } else { "docente" }, e.clave));
        Ok(Uuid::new_v4())
    }
    async fn publicar(&self, _: &Contexto, _: Uuid, _: bool) -> Resultado<()> {
        Ok(())
    }
    async fn borrar(&self, _: &Contexto, _: Uuid) -> Resultado<()> {
        Ok(())
    }
    async fn revisar(&self, _: &Contexto, _: Uuid, l: char) -> Resultado<serde_json::Value> {
        Ok(serde_json::json!({ "correcta": l == 'C' }))
    }
    async fn a_evaluacion(&self, _: &Contexto, _: Uuid, _: EvaluacionId) -> Resultado<Uuid> {
        Ok(Uuid::nil())
    }
    async fn reservar_ia(&self, _: &Contexto, _: Uuid, n: u8) -> Resultado<u32> {
        self.reg.anotar("reservar_ia");
        let mut c = self.cupo.lock().unwrap();
        if *c == 0 {
            return Err(ErrorDominio::Regla(ReglaIncumplida::IaNoActivada));
        }
        *c = c.saturating_sub(n as u32);
        Ok(*c)
    }
}

/// IA falsa: propone una variante buena, una que copia el original y
/// nada más (para ver que se filtra).
struct GeneradorFalso(Arc<Registro>);

#[async_trait]
impl GeneradorEjercicios for GeneradorFalso {
    async fn variantes(&self, p: &dominio::ejercicios::PedidoVariantes) -> Resultado<Vec<dominio::ejercicios::NuevoEjercicio>> {
        self.0.anotar(format!("ia:{}:{}", p.cantidad, p.grado));
        let ops: Vec<String> = ["10 m", "20 m", "45 m", "80 m", "125 m"].iter().map(|s| s.to_string()).collect();
        Ok(vec![
            dominio::ejercicios::NuevoEjercicio::parse("¿Cuánto cae en 4 s? (g = 10 m/s²)", "basico", &ops, "D", "h = 80 m").unwrap(),
            p.original.clone(),
        ])
    }
}

#[tokio::test]
async fn sin_cupo_de_ia_no_se_llama_a_ningun_proveedor() {
    let (mut l, reg) = lms(true, 1, false);
    l.generador = Arc::new(GeneradorFalso(reg.clone()));
    let e = l.generar_variantes(&ctx(), CursoId(Uuid::nil()), ORIGINAL.parse().unwrap(), "5to de secundaria", 2, None, false).await;
    assert_eq!(e, Err(ErrorDominio::Regla(ReglaIncumplida::IaNoActivada)));
    assert!(reg.vistas().contains(&"reservar_ia".to_string()));
    assert!(!reg.vistas().iter().any(|v| v.starts_with("ia:")), "la IA no se llamó: cero costo");
}

#[tokio::test]
async fn con_cupo_las_variantes_quedan_en_borrador_y_sin_copias_del_original() {
    let (mut l, reg) = lms(true, 1, false);
    l.ejercicios = Arc::new(FalsosEjercicios { reg: reg.clone(), cupo: Mutex::new(10) });
    l.generador = Arc::new(GeneradorFalso(reg.clone()));
    let ids =
        l.generar_variantes(&ctx(), CursoId(Uuid::nil()), ORIGINAL.parse().unwrap(), "5to de secundaria", 2, None, false).await.unwrap();
    assert_eq!(ids.len(), 1, "la que copia el original se descarta");
    let v = reg.vistas();
    let i_reserva = v.iter().position(|x| x == "reservar_ia").unwrap();
    let i_ia = v.iter().position(|x| x.starts_with("ia:")).unwrap();
    assert!(i_reserva < i_ia, "primero el cupo, después la IA");
    assert!(v.contains(&"variante:ia:D".to_string()));
    assert!(matches!(
        l.generar_variantes(&ctx(), CursoId(Uuid::nil()), ORIGINAL.parse().unwrap(), "5to", 9, None, false).await,
        Err(ErrorDominio::Validacion(_))
    ));
    assert!(l.revisar_ejercicio(&ctx(), Uuid::nil(), "z").await.is_err());
}

// ----------------------------------------------------------------------
// Mis cursos: editar, estado, papelera, deshacer
// ----------------------------------------------------------------------

struct FalsosCursos(Arc<Registro>);

#[async_trait]
impl RepositorioCursos for FalsosCursos {
    async fn editar(&self, _: &Contexto, _: CursoId, n: &NuevoCurso) -> Resultado<()> {
        self.0.anotar(format!("editar:{}", n.titulo));
        Ok(())
    }
    async fn cambiar_estado(&self, _: &Contexto, _: CursoId, e: &str) -> Resultado<()> {
        self.0.anotar(format!("estado:{e}"));
        Ok(())
    }
    async fn eliminar(&self, _: &Contexto, _: CursoId) -> Resultado<()> {
        self.0.anotar("papelera");
        Ok(())
    }
    async fn restaurar(&self, _: &Contexto, _: CursoId) -> Resultado<()> {
        self.0.anotar("restaurar");
        Ok(())
    }
    async fn deshacer(&self, _: &Contexto, _: CursoId) -> Resultado<String> {
        Ok("eliminar".into())
    }
    async fn papelera(&self, _: &Contexto, _: TenantId) -> Resultado<serde_json::Value> {
        Ok(serde_json::json!([]))
    }
    async fn eliminar_definitivo(&self, _: &Contexto, _: CursoId) -> Resultado<()> {
        self.0.anotar("definitivo");
        Err(ErrorDominio::Regla(ReglaIncumplida::CursoConAlumnos))
    }
}

#[tokio::test]
async fn editar_curso_valida_el_titulo_antes_de_ir_a_la_base() {
    let (l, reg) = lms(true, 1, false);
    assert!(matches!(l.editar_curso(&ctx(), CursoId(Uuid::nil()), "x", "").await, Err(ErrorDominio::Validacion(_))));
    assert!(!reg.vistas().iter().any(|v| v.starts_with("editar:")));
    l.editar_curso(&ctx(), CursoId(Uuid::nil()), "  Óptica geométrica ", "Lentes").await.unwrap();
    assert!(reg.vistas().contains(&"editar:Óptica geométrica".to_string()));
}

#[tokio::test]
async fn estado_de_curso_solo_borrador_archivado_o_publicado() {
    let (l, reg) = lms(true, 1, false);
    l.cambiar_estado_curso(&ctx(), CursoId(Uuid::nil()), "archivado").await.unwrap();
    assert!(reg.vistas().contains(&"estado:archivado".to_string()));
    assert!(matches!(l.cambiar_estado_curso(&ctx(), CursoId(Uuid::nil()), "oculto").await, Err(ErrorDominio::Validacion(_))));
}

#[tokio::test]
async fn borrar_para_siempre_no_toca_el_almacen_si_la_base_lo_rechaza() {
    let (l, reg) = lms(true, 1, false);
    let e = l.eliminar_curso_definitivo(&ctx(), CursoId(Uuid::nil())).await;
    assert_eq!(e, Err(ErrorDominio::Regla(ReglaIncumplida::CursoConAlumnos)));
    assert!(reg.vistas().contains(&"definitivo".to_string()));
    assert!(!reg.vistas().contains(&"eliminar_objeto".to_string()));
}

// ----------------------------------------------------------------------
// Pedidos de ejercicios alternativos
// ----------------------------------------------------------------------

struct FalsosPedidos(Arc<Registro>);

#[async_trait]
impl RepositorioPedidos for FalsosPedidos {
    async fn crear(
        &self,
        _: &Contexto,
        _: CursoId,
        material: Option<Uuid>,
        _: Option<Uuid>,
        p: &dominio::ejercicios::PedidoEjercicios,
    ) -> Resultado<Uuid> {
        self.0.anotar(format!("pedido:{}:{}", material.is_some(), p.cantidad));
        Ok(Uuid::new_v4())
    }
    async fn del_curso(&self, _: &Contexto, _: CursoId) -> Resultado<serde_json::Value> {
        Ok(serde_json::json!([]))
    }
    async fn pendientes(&self, _: &Contexto, _: TenantId) -> Resultado<serde_json::Value> {
        Ok(serde_json::json!([]))
    }
    async fn cambiar(&self, _: &Contexto, _: Uuid, accion: &str, _: Option<&str>) -> Resultado<()> {
        self.0.anotar(format!("pedido-{accion}"));
        Ok(())
    }
    async fn guardar(&self, _: &Contexto, _: Uuid, n: u32, _: Option<Uuid>, _: &dominio::ejercicios::NuevoEjercicio) -> Resultado<Uuid> {
        self.0.anotar(format!("guardar:{n}"));
        Ok(Uuid::nil())
    }
}

fn pedido(cantidad: u8) -> dominio::ejercicios::PedidoEjercicios {
    dominio::ejercicios::PedidoEjercicios {
        grado: "5to de secundaria".into(),
        cantidad,
        pct_basico: 40,
        pct_intermedio: 40,
        pct_avanzado: 20,
        con_figuras: false,
        fuentes: "documento".into(),
        notas: String::new(),
    }
}

#[tokio::test]
async fn un_pedido_de_alternativos_no_llama_a_ninguna_ia() {
    let (mut l, reg) = lms(true, 1, false);
    l.generador = Arc::new(GeneradorFalso(reg.clone()));
    l.crear_pedido_ejercicios(&ctx(), CursoId(Uuid::nil()), Some(Uuid::nil()), None, &pedido(12)).await.unwrap();
    assert!(reg.vistas().contains(&"pedido:true:12".to_string()));
    assert!(!reg.vistas().iter().any(|v| v.starts_with("ia:")), "el pedido espera al conector");
    assert!(matches!(
        l.crear_pedido_ejercicios(&ctx(), CursoId(Uuid::nil()), Some(Uuid::nil()), Some(Uuid::nil()), &pedido(3)).await,
        Err(ErrorDominio::Validacion(_))
    ));
    assert!(matches!(l.cambiar_pedido(&ctx(), Uuid::nil(), "borrar", None).await, Err(ErrorDominio::Validacion(_))));
}

// ----------------------------------------------------------------------
// Matrícula por grupos
// ----------------------------------------------------------------------

struct FalsaMatricula(Arc<Registro>);

#[async_trait]
impl RepositorioMatricula for FalsaMatricula {
    async fn llamar(&self, _: &Contexto, op: OpMatricula, args: serde_json::Value) -> Resultado<serde_json::Value> {
        self.0.anotar(format!("{}:{}", op.funcion(), args));
        Ok(serde_json::json!(Uuid::nil()))
    }
}

#[tokio::test]
async fn matricula_valida_antes_de_llamar_a_la_base() {
    use crate::matricula::{DatosHorario, DatosPeriodo};
    let (l, reg) = lms(true, 1, false);
    let mal = DatosPeriodo { id: None, nombre: "Ciclo I", inicio: "2027-03-31", fin: "2027-03-01", plan: None };
    assert!(matches!(l.guardar_periodo(&ctx(), "cartec", mal).await, Err(ErrorDominio::Validacion(_))));
    let bien = DatosPeriodo { id: None, nombre: " Ciclo I ", inicio: "2027-03-01", fin: "2027-07-31", plan: None };
    l.guardar_periodo(&ctx(), "cartec", bien).await.unwrap();
    assert!(reg.vistas().iter().any(|v| v.starts_with("guardar_periodo:") && v.contains("\"Ciclo I\"")));
    let choque = DatosHorario { id: None, curso: Uuid::nil(), dia: 8, inicio: "08:00", fin: "09:00", lugar: None };
    assert!(matches!(l.guardar_horario(&ctx(), Uuid::nil(), choque).await, Err(ErrorDominio::Validacion(_))));
    let al_reves = DatosHorario { id: None, curso: Uuid::nil(), dia: 1, inicio: "10:00", fin: "09:00", lugar: None };
    assert!(matches!(l.guardar_horario(&ctx(), Uuid::nil(), al_reves).await, Err(ErrorDominio::Validacion(_))));
    assert!(matches!(l.calendario(&ctx(), "cartec", "2027-01-01", "2027-05-01", None).await, Err(ErrorDominio::Validacion(_))));
    assert!(matches!(
        l.asignar_curso_alumno(&ctx(), Uuid::nil(), Uuid::nil(), Uuid::nil(), Some("borrar")).await,
        Err(ErrorDominio::Validacion(_))
    ));
}

struct FalsaCuenta(Arc<Registro>);
#[async_trait]
impl RepositorioCuenta for FalsaCuenta {
    async fn llamar(&self, _: &Contexto, op: OpCuenta, args: serde_json::Value) -> Resultado<serde_json::Value> {
        self.0.anotar(format!("{}:{}", op.funcion(), args));
        Ok(serde_json::Value::Null)
    }
}

#[tokio::test]
async fn perfil_valida_antes_de_llamar_a_la_base() {
    let (lms, reg) = lms(true, 1, false);
    let c = ctx();
    assert!(matches!(lms.guardar_mi_perfil(&c, "A", None).await, Err(ErrorDominio::Regla(ReglaIncumplida::NombreInvalido))));
    assert!(matches!(
        lms.guardar_mi_perfil(&c, "Ana Pérez", Some("llámame")).await,
        Err(ErrorDominio::Regla(ReglaIncumplida::TelefonoInvalido))
    ));
    assert!(matches!(lms.guardar_mi_foto(&c, Some("https://x/y.png")).await, Err(ErrorDominio::Regla(ReglaIncumplida::FotoInvalida))));
    assert!(matches!(
        lms.guardar_preferencias(&c, &serde_json::json!({"es_admin": true})).await,
        Err(ErrorDominio::Regla(ReglaIncumplida::PreferenciaInvalida))
    ));
    assert!(reg.vistas().iter().all(|l| !l.starts_with("guardar_")), "nada llegó a la base");
    lms.guardar_mi_perfil(&c, "  Ana Pérez ", Some(" +51 987 654 321 ")).await.unwrap();
    lms.guardar_preferencias(&c, &serde_json::json!({"tema": "oscuro"})).await.unwrap();
    assert!(reg
        .vistas()
        .iter()
        .any(|l| l.starts_with("guardar_mi_perfil:") && l.contains("\"Ana Pérez\"") && l.contains("+51 987 654 321")));
    // Cambiar la contraseña: la nueva distinta y con el largo mínimo.
    assert!(lms.cambiar_contrasena("s=1", "clave-vieja-123", "clave-vieja-123", false).await.is_err());
    assert!(lms.cambiar_contrasena("s=1", "clave-vieja-123", "corta", false).await.is_err());
    assert!(lms.cerrar_sesion("s=1", "id con espacios").await.is_err());
}
