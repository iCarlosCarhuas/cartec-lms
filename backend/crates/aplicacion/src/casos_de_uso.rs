//! Casos de uso: cada método es una acción completa del negocio.
//! Orquestan puertos y aplican reglas del dominio. No saben de HTTP.

use std::sync::Arc;

use uuid::Uuid;

use dominio::aprendizaje::{Avance, ContenidoLeccion, CursoEnProgreso};
use dominio::catalogo::{EstructuraCurso, NuevoCurso, ResumenCurso, TerminoBusqueda};
use dominio::certificado::{CertificadoVerificado, CodigoCertificado};
use dominio::evaluacion::{EvaluacionParaRendir, RespuestasEnviadas, ResultadoIntento};
use dominio::identidad::{
    ActivacionDobleFactor, CodigoSegundoPaso, Contrasena, Credenciales, Email, Ingreso, NombrePersona, Registro, Sesion, TokenAcceso,
    TokenDesafio, TokenRestablecer, TokenSesion,
};
use dominio::ids::{CategoriaId, CursoId, EvaluacionId, InscripcionId, LeccionId, OpcionId, PreguntaId};
use dominio::institucion::{Institucion, Slug};
use dominio::reportes::{EstadisticasPublicas, FilaReporte};
use dominio::{ErrorDominio, ReglaIncumplida, Resultado};

use crate::puertos::*;

#[derive(Clone)]
pub struct Lms {
    pub identidad: Arc<dyn ProveedorIdentidad>,
    pub acceso: Arc<dyn RepositorioAcceso>,
    pub catalogo: Arc<dyn RepositorioCatalogo>,
    pub aprendizaje: Arc<dyn RepositorioAprendizaje>,
    pub evaluaciones: Arc<dyn RepositorioEvaluaciones>,
    pub gestion: Arc<dyn RepositorioGestion>,
    pub materiales: Arc<dyn RepositorioMateriales>,
    pub almacen: Arc<dyn AlmacenArchivos>,
    pub notificador: Arc<dyn Notificador>,
    pub ejercicios: Arc<dyn RepositorioEjercicios>,
    pub generador: Arc<dyn GeneradorEjercicios>,
    pub cursos: Arc<dyn RepositorioCursos>,
    pub pedidos: Arc<dyn RepositorioPedidos>,
    pub matricula: Arc<dyn RepositorioMatricula>,
    pub cuenta: Arc<dyn RepositorioCuenta>,
}

/// Cuántos intentos se permiten, por IP y por correo, en una ventana.
#[derive(Clone, Copy)]
struct Limite {
    por_ip: u32,
    por_correo: u32,
    segundos: u32,
}
/// Pedidos que pueden mandar un correo: pocos por hora.
const LIMITE_CORREOS: Limite = Limite { por_ip: 10, por_correo: 3, segundos: 3600 };
/// Ingresos: más holgado (una persona se equivoca de contraseña).
const LIMITE_INGRESOS: Limite = Limite { por_ip: 30, por_correo: 10, segundos: 900 };
/// Códigos del doble factor por IP (Auth además bloquea la cuenta tras 10 malos).
const LIMITE_SEGUNDO_PASO: u32 = 20;

/// Detalle de un curso tal como lo ve quien pregunta.
#[derive(Debug, Clone, PartialEq)]
pub struct DetalleCurso {
    pub estructura: EstructuraCurso,
    pub personal: VistaPersonal,
    pub avance: Option<Avance>,
}

impl Lms {
    // ------------------------------------------------------------------
    // Identidad
    // ------------------------------------------------------------------

    /// Crea la cuenta, solo si la academia ya autorizó ese correo (así no
    /// quedan cuentas sueltas ni se gasta Auth en correos al azar).
    /// * Correo no autorizado: responde IGUAL que uno autorizado ("revisa
    ///   tu correo") sin llamar a Auth: un bot no aprende qué correos hay.
    /// * Con verificación de correo (lo normal): no hay sesión todavía;
    ///   su acceso se activa en su primer ingreso.
    pub async fn registrar(&self, slug: &str, email: &str, contrasena: &str, nombre: &str, ip: Option<&str>) -> Resultado<Registro> {
        let slug = Slug::parse(slug)?;
        let credenciales = Credenciales::parse(email, contrasena)?;
        let nombre = NombrePersona::parse(nombre)?;
        self.limitar("registro", ip, &credenciales.email, LIMITE_CORREOS).await?;

        if !self.acceso.correo_autorizado(&slug, &credenciales.email).await? {
            tracing::info!(institucion = slug.as_str(), "registro de un correo no autorizado (sin llamar a Auth)");
            return Ok(Registro::VerificarCorreo);
        }

        let registro = self.identidad.registrar(&credenciales, &nombre).await?;
        if let Registro::ConSesion(sesion) = &registro {
            // Sin verificación de correo: activa su acceso ya.
            self.verificar_acceso(sesion, &slug).await?;
        }
        tracing::info!(institucion = slug.as_str(), verificar = matches!(registro, Registro::VerificarCorreo), "cuenta registrada");
        Ok(registro)
    }

    /// Ingresa y activa el acceso en la institución desde la que entra.
    /// Si la cuenta tiene doble factor devuelve `SegundoPaso`: la
    /// contraseña estuvo bien pero todavía no hay sesión.
    pub async fn ingresar(&self, email: &str, contrasena: &str, institucion: Option<&str>, ip: Option<&str>) -> Resultado<Ingreso> {
        // Mismo error para "correo no existe" y "contraseña mala": no
        // revelamos qué correos tienen cuenta (enumeración, OWASP A07).
        let credenciales = Credenciales::parse(email, contrasena).map_err(|_| ErrorDominio::CredencialesInvalidas)?;
        self.limitar("ingreso", ip, &credenciales.email, LIMITE_INGRESOS).await?;
        let ingreso = self.identidad.ingresar(&credenciales).await?;
        if let (Ingreso::Listo(sesion), Some(slug)) = (&ingreso, institucion) {
            self.verificar_acceso(sesion, &Slug::parse(slug)?).await?;
        }
        Ok(ingreso)
    }

    /// Segundo paso del ingreso: código de la app o de respaldo.
    pub async fn segundo_paso(&self, desafio: &str, codigo: &str, institucion: Option<&str>, ip: Option<&str>) -> Resultado<Sesion> {
        let desafio = TokenDesafio::parse(desafio).map_err(|_| ErrorDominio::Regla(ReglaIncumplida::SegundoPasoVencido))?;
        let codigo = CodigoSegundoPaso::parse(codigo)?;
        if let Some(ip) = ip {
            match self.acceso.permitir_intento(&format!("segundo-paso:ip:{ip}"), LIMITE_SEGUNDO_PASO, 900).await {
                Ok(true) => {}
                Ok(false) => return Err(ErrorDominio::DemasiadosIntentos),
                Err(e) => tracing::warn!(error = %e, "el limitador no respondió; sigo"),
            }
        }
        let sesion = self.identidad.segundo_paso(&desafio, &codigo).await?;
        if let Some(slug) = institucion {
            self.verificar_acceso(&sesion, &Slug::parse(slug)?).await?;
        }
        tracing::info!("ingreso con doble factor");
        Ok(sesion)
    }

    /// Activar el doble factor: pide la contraseña de nuevo (que no baste
    /// con una sesión robada) y devuelve el QR y los códigos de respaldo.
    pub async fn activar_doble_factor(&self, sesion: &str, contrasena: &str) -> Resultado<ActivacionDobleFactor> {
        let contrasena = Contrasena::parse(contrasena).map_err(|_| ErrorDominio::CredencialesInvalidas)?;
        self.identidad.activar_doble_factor(&TokenSesion::parse(sesion)?, &contrasena).await
    }

    pub async fn confirmar_doble_factor(&self, sesion: &str, codigo: &str) -> Resultado<Option<Sesion>> {
        let codigo = CodigoSegundoPaso::parse(codigo)?;
        let nueva = self.identidad.confirmar_doble_factor(&TokenSesion::parse(sesion)?, &codigo).await?;
        tracing::info!("doble factor activado");
        Ok(nueva)
    }

    /// Para pasar el doble factor a un celular nuevo (con la contraseña).
    pub async fn uri_doble_factor(&self, sesion: &str, contrasena: &str) -> Resultado<ActivacionDobleFactor> {
        let contrasena = Contrasena::parse(contrasena).map_err(|_| ErrorDominio::CredencialesInvalidas)?;
        let uri = self.identidad.uri_doble_factor(&TokenSesion::parse(sesion)?, &contrasena).await?;
        Ok(ActivacionDobleFactor { uri_totp: uri, codigos_respaldo: vec![] })
    }

    pub async fn nuevos_codigos_respaldo(&self, sesion: &str, contrasena: &str) -> Resultado<Vec<String>> {
        let contrasena = Contrasena::parse(contrasena).map_err(|_| ErrorDominio::CredencialesInvalidas)?;
        self.identidad.nuevos_codigos_respaldo(&TokenSesion::parse(sesion)?, &contrasena).await
    }

    /// Activa (o consulta) el acceso. Si no puede entrar (no autorizado,
    /// revocado, vencido) cerramos la sesión recién abierta y devolvemos
    /// un error con un mensaje claro: nada queda a medias.
    async fn verificar_acceso(&self, sesion: &Sesion, slug: &Slug) -> Resultado<()> {
        let ctx = Contexto::con_token(sesion.acceso.clone());
        let estado = self.acceso.activar_acceso(&ctx, slug, sesion.nombre.as_ref()).await?;
        if let Some(error) = estado.como_error() {
            if let Err(e) = self.identidad.salir(&sesion.sesion).await {
                tracing::warn!(error = %e, "no pude cerrar la sesión sin acceso");
            }
            tracing::info!(institucion = slug.as_str(), ?estado, "ingreso sin acceso");
            return Err(error);
        }
        Ok(())
    }

    /// Límite por IP y por correo, guardado en la base con expiración.
    /// Si el limitador mismo falla, dejamos pasar (mejor que bloquear a
    /// todos) y queda en el log.
    async fn limitar(&self, accion: &str, ip: Option<&str>, email: &Email, l: Limite) -> Resultado<()> {
        let mut claves = vec![(format!("{accion}:correo:{}", email.as_str()), l.por_correo)];
        if let Some(ip) = ip {
            claves.push((format!("{accion}:ip:{ip}"), l.por_ip));
        }
        for (clave, max) in claves {
            match self.acceso.permitir_intento(&clave, max, l.segundos).await {
                Ok(true) => {}
                Ok(false) => {
                    tracing::warn!(accion, "límite de intentos alcanzado");
                    return Err(ErrorDominio::DemasiadosIntentos);
                }
                Err(e) => tracing::warn!(error = %e, "el limitador no respondió; sigo"),
            }
        }
        Ok(())
    }

    /// Reenviar el enlace de verificación. Pide el correo Y la contraseña.
    /// Orden: límite de intentos → ¿correo de la academia? (solo la base;
    /// si no, se corta aquí sin tocar Auth) → Auth comprueba la contraseña
    /// → solo si está bien y falta verificar, se pide el correo.
    pub async fn reenviar_verificacion(&self, slug: &str, email: &str, contrasena: &str, ip: Option<&str>) -> Resultado<()> {
        let slug = Slug::parse(slug)?;
        let credenciales = Credenciales::parse(email, contrasena).map_err(|_| ErrorDominio::CredencialesInvalidas)?;
        self.limitar("correo", ip, &credenciales.email, LIMITE_CORREOS).await?;
        // Un correo que la academia no aprobó ni siquiera llega a Auth. La
        // respuesta es la misma que con una contraseña mala (no revela nada).
        if !self.acceso.correo_autorizado(&slug, &credenciales.email).await? {
            tracing::info!(institucion = slug.as_str(), "reenvío de un correo no autorizado (sin llamar a Auth)");
            return Err(ErrorDominio::CredencialesInvalidas);
        }
        match self.identidad.ingresar(&credenciales).await {
            // Con doble factor ya estaba verificado (sin sesión que cerrar).
            Ok(Ingreso::SegundoPaso(_)) => Err(ErrorDominio::Regla(ReglaIncumplida::CorreoYaVerificado)),
            // Ya estaba verificado: no hace falta ningún correo.
            Ok(Ingreso::Listo(sesion)) => {
                if let Err(e) = self.identidad.salir(&sesion.sesion).await {
                    tracing::warn!(error = %e, "no pude cerrar la sesión de prueba");
                }
                Err(ErrorDominio::Regla(ReglaIncumplida::CorreoYaVerificado))
            }
            Err(ErrorDominio::Regla(ReglaIncumplida::CorreoSinVerificar)) => {
                self.identidad.reenviar_verificacion(&credenciales.email).await?;
                tracing::info!(institucion = slug.as_str(), "verificación reenviada por Auth");
                Ok(())
            }
            Err(e) => Err(e),
        }
    }

    /// "Olvidé mi contraseña": solo llama a Auth (y gasta un correo) si el
    /// correo es de la academia. La respuesta es la misma en los dos casos.
    pub async fn pedir_restablecer(&self, slug: &str, email: &str, ip: Option<&str>) -> Resultado<()> {
        let (slug, email) = (Slug::parse(slug)?, Email::parse(email)?);
        self.limitar("correo", ip, &email, LIMITE_CORREOS).await?;
        if self.acceso.correo_autorizado(&slug, &email).await? {
            self.identidad.pedir_restablecer(&email).await?;
            tracing::info!(institucion = slug.as_str(), "enlace de contraseña pedido a Auth");
        } else {
            tracing::info!(institucion = slug.as_str(), "olvidé contraseña de un correo no autorizado (sin llamar a Auth)");
        }
        Ok(())
    }

    pub async fn restablecer(&self, token: &str, contrasena: &str) -> Resultado<()> {
        let token = TokenRestablecer::parse(token)?;
        let nueva = Contrasena::parse(contrasena)?;
        self.identidad.restablecer(&token, &nueva).await
    }

    pub async fn renovar(&self, sesion: &str) -> Resultado<TokenAcceso> {
        self.identidad.renovar(&TokenSesion::parse(sesion)?).await
    }

    pub async fn salir(&self, sesion: &str) -> Resultado<()> {
        self.identidad.salir(&TokenSesion::parse(sesion)?).await
    }

    // ------------------------------------------------------------------
    // Catálogo
    // ------------------------------------------------------------------

    pub async fn catalogo(&self, ctx: &Contexto, slug: &str, q: Option<&str>) -> Resultado<(Institucion, Vec<ResumenCurso>)> {
        let institucion = self.catalogo.institucion(&Slug::parse(slug)?).await?;
        let busqueda = TerminoBusqueda::parse(q);
        let cursos = self.catalogo.cursos_publicados(ctx, institucion.id, busqueda.as_ref()).await?;
        Ok((institucion, cursos))
    }

    pub async fn estadisticas(&self, slug: &str) -> Resultado<EstadisticasPublicas> {
        self.catalogo.estadisticas(&Slug::parse(slug)?).await
    }

    pub async fn detalle_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<DetalleCurso> {
        let estructura = self.catalogo.estructura(ctx, curso).await?;
        let personal = if ctx.acceso.is_some() { self.catalogo.vista_personal(ctx, curso).await? } else { VistaPersonal::default() };
        let avance = personal
            .inscrito
            .then(|| Avance { completadas: personal.lecciones_completadas.len() as u32, total: estructura.total_lecciones() });
        Ok(DetalleCurso { estructura, personal, avance })
    }

    pub async fn crear_curso(
        &self,
        ctx: &Contexto,
        slug: &str,
        titulo: &str,
        descripcion: &str,
        categoria: Option<Uuid>,
    ) -> Resultado<CursoId> {
        ctx.requiere_sesion()?;
        let nuevo = NuevoCurso::parse(titulo, descripcion, categoria.map(CategoriaId))?;
        let institucion = self.catalogo.institucion(&Slug::parse(slug)?).await?;
        self.catalogo.crear_curso(ctx, institucion.id, &nuevo).await
    }

    /// Regla del dominio: no se publica un curso sin lecciones.
    pub async fn publicar_curso(&self, ctx: &Contexto, curso: CursoId) -> Resultado<()> {
        ctx.requiere_sesion()?;
        let estructura = self.catalogo.estructura(ctx, curso).await?;
        estructura.validar_publicable()?;
        self.catalogo.publicar(ctx, curso).await
    }

    pub async fn reporte(&self, ctx: &Contexto, slug: &str) -> Resultado<Vec<FilaReporte>> {
        ctx.requiere_sesion()?;
        let institucion = self.catalogo.institucion(&Slug::parse(slug)?).await?;
        self.catalogo.reporte(ctx, institucion.id).await
    }

    // ------------------------------------------------------------------
    // Aprendizaje
    // ------------------------------------------------------------------

    /// Inscribirse en un curso (idempotente). Solo puede quien tiene
    /// acceso vigente a la institución: lo revisa la RLS.
    pub async fn inscribirme(&self, ctx: &Contexto, slug: &str, curso: CursoId) -> Resultado<InscripcionId> {
        ctx.requiere_sesion()?;
        Slug::parse(slug)?;
        self.aprendizaje.inscribir(ctx, curso).await
    }

    pub async fn contenido_leccion(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<ContenidoLeccion> {
        ctx.requiere_sesion()?;
        self.aprendizaje.contenido(ctx, leccion).await
    }

    pub async fn completar_leccion(&self, ctx: &Contexto, leccion: LeccionId) -> Resultado<bool> {
        ctx.requiere_sesion()?;
        self.aprendizaje.completar(ctx, leccion).await
    }

    pub async fn mi_aprendizaje(&self, ctx: &Contexto) -> Resultado<Vec<CursoEnProgreso>> {
        ctx.requiere_sesion()?;
        self.aprendizaje.mis_cursos(ctx).await
    }

    // ------------------------------------------------------------------
    // Evaluaciones y certificados
    // ------------------------------------------------------------------

    pub async fn evaluacion(&self, ctx: &Contexto, id: EvaluacionId) -> Resultado<EvaluacionParaRendir> {
        ctx.requiere_sesion()?;
        self.evaluaciones.para_rendir(ctx, id).await
    }

    /// Valida la forma en el dominio, califica en la base (atómico) y, si
    /// salió certificado, avisa. Si el aviso falla, el certificado ya está
    /// emitido: solo se registra el problema.
    pub async fn rendir(&self, ctx: &Contexto, id: EvaluacionId, crudas: Vec<(Uuid, Vec<Uuid>)>) -> Resultado<ResultadoIntento> {
        ctx.requiere_sesion()?;
        let evaluacion = self.evaluaciones.para_rendir(ctx, id).await?;
        let crudas = crudas.into_iter().map(|(p, os)| (PreguntaId(p), os.into_iter().map(OpcionId).collect())).collect();
        let respuestas = RespuestasEnviadas::validar(&evaluacion, crudas)?;
        let resultado = self.evaluaciones.enviar(ctx, id, &respuestas).await?;

        if let Some(codigo) = &resultado.certificado {
            if let Err(e) = self.notificador.certificado_emitido(codigo, &evaluacion.titulo).await {
                tracing::warn!(error = %e, "no se pudo avisar del certificado");
            }
        }
        Ok(resultado)
    }

    pub async fn verificar_certificado(&self, codigo: &str) -> Resultado<CertificadoVerificado> {
        let codigo = CodigoCertificado::parse(codigo)?;
        self.evaluaciones.verificar(&codigo).await?.ok_or(ErrorDominio::NoEncontrado("certificado"))
    }
}

#[cfg(test)]
mod tests;
