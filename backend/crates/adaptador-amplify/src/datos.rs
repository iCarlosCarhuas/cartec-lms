//! Repositorios sobre el Data API (sintaxis PostgREST).
//!
//! Cheat-sheet PostgREST usado aquí:
//!   select=id,titulo,categoria:categorias(nombre)   -> columnas + JOIN embebido con alias
//!   estado=eq.publicado                             -> WHERE estado = 'publicado'
//!   busqueda=wfts(spanish).caída libre              -> búsqueda de texto completo
//!   modulos.order=orden.asc                         -> ORDER BY dentro del embebido
//!   POST /rest/rpc/<fn> {"p_x": ...}                -> SELECT * FROM fn(p_x => ...)
//! Los valores van como parámetros de la URL (codificados por reqwest):
//! no armamos SQL a mano en ningún lugar (OWASP A03: inyección).

use async_trait::async_trait;
use reqwest::Method;
use serde::{Deserialize, Deserializer};
use serde_json::json;
use uuid::Uuid;

use aplicacion::puertos::{RepositorioAprendizaje, RepositorioCatalogo, RepositorioEvaluaciones, VistaPersonal};
use aplicacion::Contexto;
use dominio::aprendizaje::{Avance, ContenidoLeccion, CursoEnProgreso, SiguienteLeccion};
use dominio::catalogo::{EstructuraCurso, EvaluacionResumen, Leccion, Modulo, NuevoCurso, ResumenCurso, TerminoBusqueda};
use dominio::certificado::{CertificadoVerificado, CodigoCertificado};
use dominio::evaluacion::{EvaluacionParaRendir, OpcionParaRendir, PreguntaParaRendir, RespuestasEnviadas, ResultadoIntento};
use dominio::ids::*;
use dominio::institucion::{Institucion, Slug};
use dominio::reportes::{EstadisticasPublicas, FilaReporte};
use dominio::video::VideoExterno;
use dominio::{ErrorDominio, Resultado};

use crate::cliente::ClienteAmplify;

const SELECT_CURSO: &str = "id,titulo,descripcion,estado,categoria:categorias(nombre)";

/// PostgREST devuelve `numeric` como número JSON, pero aceptamos también
/// texto por si el proxy lo serializa distinto.
fn numero<'de, D: Deserializer<'de>>(d: D) -> Result<f64, D::Error> {
    #[derive(Deserialize)]
    #[serde(untagged)]
    enum N {
        F(f64),
        S(String),
    }
    match N::deserialize(d)? {
        N::F(f) => Ok(f),
        N::S(s) => s.parse().map_err(serde::de::Error::custom),
    }
}

fn primero<T>(filas: Vec<T>, que: &'static str) -> Resultado<T> {
    filas.into_iter().next().ok_or(ErrorDominio::NoEncontrado(que))
}

// ----------------------------------------------------------------------
// Filas tal como llegan del Data API (DTOs del adaptador)
// ----------------------------------------------------------------------

#[derive(Deserialize)]
struct FilaTenant {
    id: Uuid,
    slug: String,
    nombre: String,
    registro_abierto: bool,
}

#[derive(Deserialize)]
struct FilaNombre {
    nombre: String,
}

#[derive(Deserialize)]
struct FilaCurso {
    id: Uuid,
    titulo: String,
    descripcion: String,
    estado: String,
    categoria: Option<FilaNombre>,
}

impl FilaCurso {
    fn a_dominio(self) -> Resultado<ResumenCurso> {
        Ok(ResumenCurso {
            id: CursoId(self.id),
            titulo: self.titulo,
            descripcion: self.descripcion,
            categoria: self.categoria.map(|c| c.nombre),
            estado: self.estado.parse()?,
            equipo: Default::default(),
        })
    }
}

#[derive(Deserialize)]
struct FilaLeccion {
    id: Uuid,
    titulo: String,
    tipo: String,
    duracion_min: Option<u16>,
    orden: i16,
}

#[derive(Deserialize)]
struct FilaModulo {
    id: Uuid,
    titulo: String,
    orden: i16,
    lecciones: Vec<FilaLeccion>,
}

#[derive(Deserialize)]
struct FilaEstructura {
    #[serde(flatten)]
    curso: FilaCurso,
    modulos: Vec<FilaModulo>,
}

#[derive(Deserialize)]
struct FilaEstado {
    lecciones_completadas: Vec<Uuid>,
}

#[derive(Deserialize)]
struct FilaEvaluacionResumen {
    id: Uuid,
    titulo: String,
    modulo_id: Option<Uuid>,
}

#[derive(Deserialize)]
struct FilaAvance {
    inscripcion_id: Uuid,
    curso_id: Uuid,
    curso_titulo: String,
    lecciones_total: u32,
    lecciones_completadas: u32,
    ultima_actividad: Option<String>,
    siguiente_leccion_id: Option<Uuid>,
    siguiente_leccion_titulo: Option<String>,
}

#[derive(Deserialize)]
struct FilaContenido {
    cuerpo: String,
    video_proveedor: Option<String>,
    video_id: Option<String>,
    recurso_clave: Option<String>,
}

#[derive(Deserialize)]
struct FilaOpcion {
    id: Uuid,
    texto: String,
}

#[derive(Deserialize)]
struct FilaPregunta {
    id: Uuid,
    enunciado: String,
    #[serde(deserialize_with = "numero")]
    puntaje: f64,
    opciones: Vec<FilaOpcion>,
}

#[derive(Deserialize)]
struct FilaEvaluacion {
    id: Uuid,
    titulo: String,
    #[serde(deserialize_with = "numero")]
    nota_aprobacion: f64,
    max_intentos: u16,
    modulo_id: Option<Uuid>,
    preguntas: Vec<FilaPregunta>,
}

#[derive(Deserialize)]
struct FilaResultado {
    numero: u16,
    #[serde(deserialize_with = "numero")]
    nota: f64,
    aprobado: bool,
    #[serde(deserialize_with = "numero")]
    nota_aprobacion: f64,
    intentos_restantes: i32,
    certificado_codigo: Option<String>,
}

#[derive(Deserialize)]
struct FilaCertificado {
    codigo: String,
    institucion: String,
    curso: String,
    alumno: String,
    emitido_en: String,
}

#[derive(Deserialize)]
struct FilaEstadisticas {
    cursos_activos: u64,
    alumnos: u64,
    certificados: u64,
    #[serde(deserialize_with = "numero")]
    tasa_aprobacion: f64,
}

#[derive(Deserialize)]
struct FilaReporteDb {
    curso_id: Uuid,
    titulo: String,
    estado: String,
    inscritos: u64,
    certificados: u64,
    #[serde(deserialize_with = "numero")]
    avance_promedio: f64,
    intentos: u64,
    #[serde(deserialize_with = "numero")]
    nota_promedio: f64,
    #[serde(deserialize_with = "numero")]
    tasa_aprobacion: f64,
}

#[derive(Deserialize)]
struct FilaId {
    id: Uuid,
}

// ----------------------------------------------------------------------
// Catálogo
// ----------------------------------------------------------------------

#[async_trait]
impl RepositorioCatalogo for ClienteAmplify {
    async fn institucion(&self, slug: &Slug) -> Resultado<Institucion> {
        let filas: Vec<FilaTenant> = self
            .leer(
                &Contexto::visitante(),
                "tenants",
                &[("select", "id,slug,nombre,registro_abierto".into()), ("slug", format!("eq.{}", slug.as_str()))],
            )
            .await?;
        let t = primero(filas, "institución")?;
        Ok(Institucion { id: TenantId(t.id), slug: Slug::parse(&t.slug)?, nombre: t.nombre, registro_abierto: t.registro_abierto })
    }

    async fn cursos_publicados(
        &self,
        ctx: &Contexto,
        tenant: TenantId,
        busqueda: Option<&TerminoBusqueda>,
    ) -> Resultado<Vec<ResumenCurso>> {
        let mut q = vec![
            ("select", SELECT_CURSO.to_string()),
            ("tenant_id", format!("eq.{tenant}")),
            ("estado", "eq.publicado".to_string()),
            ("order", "titulo.asc".to_string()),
            ("limit", "100".to_string()),
        ];
        if let Some(b) = busqueda {
            q.push(("busqueda", format!("wfts(spanish).{}", b.as_str())));
        }
        let filas: Vec<FilaCurso> = self.leer(ctx, "cursos", &q).await?;
        let mut cursos = filas.into_iter().map(FilaCurso::a_dominio).collect::<Resultado<Vec<_>>>()?;
        self.con_equipo(ctx, &mut cursos).await;
        Ok(cursos)
    }

    async fn estructura(&self, ctx: &Contexto, curso: CursoId) -> Resultado<EstructuraCurso> {
        let filas: Vec<FilaEstructura> = self
            .leer(
                ctx,
                "cursos",
                &[
                    ("select", format!("{SELECT_CURSO},modulos(id,titulo,orden,lecciones(id,titulo,tipo,duracion_min,orden))")),
                    ("id", format!("eq.{curso}")),
                    ("modulos.order", "orden.asc".into()),
                    ("modulos.lecciones.order", "orden.asc".into()),
                ],
            )
            .await?;
        let f = primero(filas, "curso")?;
        let modulos = f
            .modulos
            .into_iter()
            .map(|m| {
                Ok(Modulo {
                    id: ModuloId(m.id),
                    titulo: m.titulo,
                    orden: m.orden,
                    lecciones: m
                        .lecciones
                        .into_iter()
                        .map(|l| {
                            Ok(Leccion {
                                id: LeccionId(l.id),
                                titulo: l.titulo,
                                tipo: l.tipo.parse()?,
                                duracion_min: l.duracion_min,
                                orden: l.orden,
                            })
                        })
                        .collect::<Resultado<_>>()?,
                })
            })
            .collect::<Resultado<_>>()?;
        let mut curso = [f.curso.a_dominio()?];
        self.con_equipo(ctx, &mut curso).await;
        let [curso] = curso;
        Ok(EstructuraCurso { curso, modulos })
    }

    async fn vista_personal(&self, ctx: &Contexto, curso: CursoId) -> Resultado<VistaPersonal> {
        let estado: Vec<FilaEstado> = self.rpc(ctx, "mi_estado_en_curso", json!({ "p_curso": curso.0 })).await?;
        let evaluaciones: Vec<FilaEvaluacionResumen> = self
            .leer(
                ctx,
                "evaluaciones",
                &[
                    ("select", "id,titulo,modulo_id".into()),
                    ("curso_id", format!("eq.{curso}")),
                    ("order", "modulo_id.asc.nullslast".into()),
                ],
            )
            .await?;
        let mio = estado.into_iter().next();
        Ok(VistaPersonal {
            inscrito: mio.is_some(),
            lecciones_completadas: mio.map(|e| e.lecciones_completadas.into_iter().map(LeccionId).collect()).unwrap_or_default(),
            evaluaciones: evaluaciones
                .into_iter()
                .map(|e| EvaluacionResumen {
                    id: EvaluacionId(e.id),
                    titulo: e.titulo,
                    es_final: e.modulo_id.is_none(),
                    modulo_id: e.modulo_id.map(ModuloId),
                })
                .collect(),
        })
    }

    async fn crear_curso(&self, ctx: &Contexto, tenant: TenantId, nuevo: &NuevoCurso) -> Resultado<CursoId> {
        let filas: Vec<FilaId> = self
            .escribir(
                ctx,
                Method::POST,
                "cursos",
                &[("select", "id".into())],
                json!({
                    "tenant_id": tenant.0,
                    "titulo": nuevo.titulo,
                    "descripcion": nuevo.descripcion,
                    "categoria_id": nuevo.categoria_id.map(|c| c.0),
                }),
            )
            .await?;
        Ok(CursoId(primero(filas, "curso creado")?.id))
    }

    async fn publicar(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()> {
        // Si RLS no deja actualizar, PostgREST devuelve 0 filas (no error).
        let filas: Vec<FilaId> = self
            .escribir(
                ctx,
                Method::PATCH,
                "cursos",
                &[("id", format!("eq.{curso}")), ("select", "id".into())],
                json!({ "estado": "publicado" }),
            )
            .await?;
        if filas.is_empty() {
            return Err(ErrorDominio::NoAutorizado);
        }
        Ok(())
    }

    async fn estadisticas(&self, slug: &Slug) -> Resultado<EstadisticasPublicas> {
        let filas: Vec<FilaEstadisticas> =
            self.rpc(&Contexto::visitante(), "estadisticas_publicas", json!({ "p_slug": slug.as_str() })).await?;
        let f = primero(filas, "estadísticas")?;
        Ok(EstadisticasPublicas {
            cursos_activos: f.cursos_activos,
            alumnos: f.alumnos,
            certificados: f.certificados,
            tasa_aprobacion: f.tasa_aprobacion,
        })
    }

    async fn reporte(&self, ctx: &Contexto, tenant: TenantId) -> Resultado<Vec<FilaReporte>> {
        let filas: Vec<FilaReporteDb> = self.rpc(ctx, "resumen_institucion", json!({ "p_tenant": tenant.0 })).await?;
        Ok(filas
            .into_iter()
            .map(|f| FilaReporte {
                curso_id: CursoId(f.curso_id),
                titulo: f.titulo,
                estado: f.estado,
                inscritos: f.inscritos,
                certificados: f.certificados,
                avance_promedio: f.avance_promedio,
                intentos: f.intentos,
                nota_promedio: f.nota_promedio,
                tasa_aprobacion: f.tasa_aprobacion,
            })
            .collect())
    }
}

// ----------------------------------------------------------------------
// Aprendizaje
// ----------------------------------------------------------------------

#[async_trait]
impl RepositorioAprendizaje for ClienteAmplify {
    async fn inscribir(&self, ctx: &Contexto, curso: CursoId) -> Resultado<InscripcionId> {
        let id: Uuid = self.rpc(ctx, "inscribirme", json!({ "p_curso": curso.0 })).await?;
        Ok(InscripcionId(id))
    }

    async fn contenido(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<ContenidoLeccion> {
        let filas: Vec<FilaContenido> = self
            .leer(
                ctx,
                "contenidos_leccion",
                &[("select", "cuerpo,video_proveedor,video_id,recurso_clave".into()), ("leccion_id", format!("eq.{leccion}"))],
            )
            .await?;
        // RLS devuelve 0 filas si no estás inscrito: lo decimos con claridad.
        let f = filas.into_iter().next().ok_or(ErrorDominio::Regla(dominio::ReglaIncumplida::NoInscrito))?;
        // La base ya validó el par; lo revalidamos: un dato raro no llega a la app.
        let video = match (f.video_proveedor.as_deref(), f.video_id.as_deref()) {
            (Some(p), Some(id)) => Some(
                VideoExterno::desde_partes(p, id).map_err(|_| ErrorDominio::NoDisponible(format!("video guardado inválido {p}:{id}")))?,
            ),
            _ => None,
        };
        Ok(ContenidoLeccion { cuerpo: f.cuerpo, video, recurso_clave: f.recurso_clave })
    }

    async fn completar(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<bool> {
        self.rpc(ctx, "completar_leccion", json!({ "p_leccion": leccion.0 })).await
    }

    async fn mis_cursos(&self, ctx: &Contexto) -> Resultado<Vec<CursoEnProgreso>> {
        let filas: Vec<FilaAvance> = self
            .leer(
                ctx,
                "v_mi_avance",
                &[
                    ("select", "inscripcion_id,curso_id,curso_titulo,lecciones_total,lecciones_completadas,ultima_actividad,siguiente_leccion_id,siguiente_leccion_titulo".into()),
                    ("order", "ultima_actividad.desc.nullslast".into()),
                ],
            )
            .await?;
        Ok(filas
            .into_iter()
            .map(|f| CursoEnProgreso {
                inscripcion_id: InscripcionId(f.inscripcion_id),
                curso_id: CursoId(f.curso_id),
                titulo: f.curso_titulo,
                avance: Avance { completadas: f.lecciones_completadas, total: f.lecciones_total },
                siguiente: match (f.siguiente_leccion_id, f.siguiente_leccion_titulo) {
                    (Some(id), Some(titulo)) => Some(SiguienteLeccion { id: LeccionId(id), titulo }),
                    _ => None,
                },
                ultima_actividad: f.ultima_actividad,
            })
            .collect())
    }
}

// ----------------------------------------------------------------------
// Evaluaciones y certificados
// ----------------------------------------------------------------------

#[async_trait]
impl RepositorioEvaluaciones for ClienteAmplify {
    async fn para_rendir(&self, ctx: &Contexto, evaluacion: EvaluacionId) -> Resultado<EvaluacionParaRendir> {
        let filas: Vec<FilaEvaluacion> = self
            .leer(
                ctx,
                "evaluaciones",
                &[
                    (
                        "select",
                        "id,titulo,nota_aprobacion,max_intentos,modulo_id,preguntas(id,enunciado,puntaje,orden,opciones(id,texto,orden))"
                            .into(),
                    ),
                    ("id", format!("eq.{evaluacion}")),
                    ("preguntas.order", "orden.asc".into()),
                    ("preguntas.opciones.order", "orden.asc".into()),
                ],
            )
            .await?;
        // 0 filas = no existe o no estás inscrito (RLS no distingue, a propósito).
        let e = filas.into_iter().next().ok_or(ErrorDominio::Regla(dominio::ReglaIncumplida::NoInscrito))?;
        Ok(EvaluacionParaRendir {
            id: EvaluacionId(e.id),
            titulo: e.titulo,
            nota_aprobacion: e.nota_aprobacion,
            max_intentos: e.max_intentos,
            es_final: e.modulo_id.is_none(),
            preguntas: e
                .preguntas
                .into_iter()
                .map(|p| PreguntaParaRendir {
                    id: PreguntaId(p.id),
                    enunciado: p.enunciado,
                    puntaje: p.puntaje,
                    opciones: p.opciones.into_iter().map(|o| OpcionParaRendir { id: OpcionId(o.id), texto: o.texto }).collect(),
                })
                .collect(),
        })
    }

    async fn enviar(&self, ctx: &Contexto, evaluacion: EvaluacionId, respuestas: &RespuestasEnviadas) -> Resultado<ResultadoIntento> {
        let cuerpo: Vec<_> = respuestas
            .items()
            .iter()
            .map(|(p, os)| json!({ "pregunta_id": p.0, "opciones": os.iter().map(|o| o.0).collect::<Vec<_>>() }))
            .collect();
        let filas: Vec<FilaResultado> =
            self.rpc(ctx, "enviar_intento", json!({ "p_evaluacion": evaluacion.0, "p_respuestas": cuerpo })).await?;
        let r = primero(filas, "resultado")?;
        Ok(ResultadoIntento {
            numero: r.numero,
            nota: r.nota,
            aprobado: r.aprobado,
            nota_aprobacion: r.nota_aprobacion,
            intentos_restantes: r.intentos_restantes.max(0) as u16,
            certificado: r.certificado_codigo.as_deref().map(CodigoCertificado::parse).transpose()?,
        })
    }

    async fn verificar(&self, codigo: &CodigoCertificado) -> Resultado<Option<CertificadoVerificado>> {
        let filas: Vec<FilaCertificado> =
            self.rpc(&Contexto::visitante(), "verificar_certificado", json!({ "p_codigo": codigo.as_str() })).await?;
        filas
            .into_iter()
            .next()
            .map(|f| {
                Ok(CertificadoVerificado {
                    codigo: CodigoCertificado::parse(&f.codigo)?,
                    institucion: f.institucion,
                    curso: f.curso,
                    alumno: f.alumno,
                    emitido_en: f.emitido_en,
                })
            })
            .transpose()
    }
}

#[cfg(test)]
mod tests;

#[derive(Deserialize)]
struct FilaEquipo {
    curso_id: Uuid,
    autor: Option<String>,
    #[serde(default)]
    docentes: Vec<String>,
}

impl ClienteAmplify {
    /// Autor y docentes a cargo (solo nombres) de varios cursos. Si la
    /// lectura falla, los cursos se muestran igual, sin esos nombres.
    pub(crate) async fn equipo_por_curso(
        &self,
        ctx: &Contexto,
        ids: &[Uuid],
    ) -> std::collections::HashMap<Uuid, dominio::catalogo::EquipoCurso> {
        if ids.is_empty() {
            return Default::default();
        }
        match self.rpc::<Vec<FilaEquipo>>(ctx, "equipo_de_cursos", json!({ "p_cursos": ids })).await {
            Ok(filas) => {
                filas.into_iter().map(|f| (f.curso_id, dominio::catalogo::EquipoCurso { autor: f.autor, docentes: f.docentes })).collect()
            }
            Err(e) => {
                tracing::warn!(error = %e, "no se pudo leer quién dicta los cursos");
                Default::default()
            }
        }
    }

    async fn con_equipo(&self, ctx: &Contexto, cursos: &mut [ResumenCurso]) {
        let ids: Vec<Uuid> = cursos.iter().map(|c| c.id.0).collect();
        let mut equipo = self.equipo_por_curso(ctx, &ids).await;
        for c in cursos {
            if let Some(e) = equipo.remove(&c.id.0) {
                c.equipo = e;
            }
        }
    }
}
