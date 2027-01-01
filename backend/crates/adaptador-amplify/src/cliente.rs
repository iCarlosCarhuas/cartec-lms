use std::time::Duration;

use reqwest::{header, Method, RequestBuilder, StatusCode};
use serde::de::DeserializeOwned;
use serde_json::Value;
use url::Url;

use aplicacion::Contexto;
use dominio::{ErrorDominio, Resultado};

use crate::errores::traducir;

#[derive(Debug, Clone)]
pub struct ConfigAmplify {
    /// AMPLIFY_BACKEND_URL (p. ej. https://xxxx.amplifygen3...; local: http://localhost:3001)
    pub backend_url: Url,
    /// AMPLIFY_BACKEND_PUBLISHABLE_KEY. No es secreta: identifica el backend.
    pub clave_publica: String,
    /// Origen del sitio (https://preview-...amplify.app). Se envía como
    /// Origin en las llamadas de Auth que usan la sesión.
    pub origen_app: Option<String>,
    pub tiempo_maximo: Duration,
}

impl ConfigAmplify {
    pub fn desde_entorno() -> Result<Self, String> {
        let url = std::env::var("AMPLIFY_BACKEND_URL").map_err(|_| "falta AMPLIFY_BACKEND_URL")?;
        let clave = std::env::var("AMPLIFY_BACKEND_PUBLISHABLE_KEY").map_err(|_| "falta AMPLIFY_BACKEND_PUBLISHABLE_KEY")?;
        // "null" es lo que deja jq cuando backend info no trajo la clave.
        if clave.trim().is_empty() || clave.trim() == "null" {
            return Err("AMPLIFY_BACKEND_PUBLISHABLE_KEY está vacía".into());
        }
        let mut backend_url = Url::parse(&url).map_err(|e| format!("AMPLIFY_BACKEND_URL inválida: {e}"))?;
        if backend_url.scheme() != "https" && backend_url.host_str() != Some("localhost") && backend_url.host_str() != Some("127.0.0.1") {
            return Err("AMPLIFY_BACKEND_URL debe usar https fuera de localhost".into());
        }
        if !backend_url.path().ends_with('/') {
            let p = format!("{}/", backend_url.path());
            backend_url.set_path(&p);
        }
        Ok(Self {
            backend_url,
            clave_publica: clave,
            origen_app: std::env::var("ORIGEN_APP").ok().filter(|s| !s.is_empty()),
            // El backend "duerme" tras 5 min sin tráfico y despierta en
            // segundos: damos margen.
            tiempo_maximo: Duration::from_secs(25),
        })
    }
}

#[derive(Clone)]
pub struct ClienteAmplify {
    pub(crate) http: reqwest::Client,
    pub(crate) cfg: ConfigAmplify,
}

impl ClienteAmplify {
    pub fn nuevo(cfg: ConfigAmplify) -> Resultado<Self> {
        let http = reqwest::Client::builder()
            .timeout(cfg.tiempo_maximo)
            .connect_timeout(Duration::from_secs(10))
            .user_agent("cartec-lms-backend/0.1")
            .https_only(cfg.backend_url.scheme() == "https")
            .build()
            .map_err(|e| ErrorDominio::NoDisponible(e.to_string()))?;
        Ok(Self { http, cfg })
    }

    pub(crate) fn url(&self, ruta: &str) -> Url {
        // ruta relativa ("rest/cursos"), nunca absoluta: no se puede
        // redirigir la petición a otro host (OWASP A10).
        self.cfg.backend_url.join(ruta.trim_start_matches('/')).expect("ruta interna válida")
    }

    pub(crate) fn peticion(&self, metodo: Method, ruta: &str, ctx: &Contexto) -> RequestBuilder {
        let mut rb =
            self.http.request(metodo, self.url(ruta)).header("apikey", &self.cfg.clave_publica).header(header::ACCEPT, "application/json");
        if let Some(t) = &ctx.acceso {
            rb = rb.bearer_auth(t.revelar());
        }
        rb
    }

    pub(crate) async fn ejecutar<T: DeserializeOwned>(&self, rb: RequestBuilder, ctx: &Contexto) -> Resultado<T> {
        let resp = rb.send().await.map_err(|e| ErrorDominio::NoDisponible(format!("red: {e}")))?;
        let estado = resp.status();
        let cuerpo = resp.text().await.map_err(|e| ErrorDominio::NoDisponible(format!("lectura: {e}")))?;
        if !estado.is_success() {
            let error = traducir(estado.as_u16(), &cuerpo, ctx.acceso.is_some());
            tracing::debug!(estado = estado.as_u16(), ?error, "el Data API rechazó la petición");
            return Err(error);
        }
        let texto = if estado == StatusCode::NO_CONTENT || cuerpo.is_empty() { "null" } else { &cuerpo };
        serde_json::from_str(texto).map_err(|e| ErrorDominio::NoDisponible(format!("respuesta inesperada: {e}")))
    }

    /// GET /rest/<tabla>?<consulta PostgREST>
    pub(crate) async fn leer<T: DeserializeOwned>(&self, ctx: &Contexto, tabla: &str, consulta: &[(&str, String)]) -> Resultado<Vec<T>> {
        let rb = self.peticion(Method::GET, &format!("rest/{tabla}"), ctx).query(consulta);
        self.ejecutar(rb, ctx).await
    }

    /// POST /rest/rpc/<función> con argumentos JSON.
    pub(crate) async fn rpc<T: DeserializeOwned>(&self, ctx: &Contexto, funcion: &str, args: Value) -> Resultado<T> {
        let rb = self.peticion(Method::POST, &format!("rest/rpc/{funcion}"), ctx).json(&args);
        self.ejecutar(rb, ctx).await
    }

    /// INSERT/UPDATE devolviendo las filas afectadas.
    pub(crate) async fn escribir<T: DeserializeOwned>(
        &self,
        ctx: &Contexto,
        metodo: Method,
        tabla: &str,
        consulta: &[(&str, String)],
        cuerpo: Value,
    ) -> Resultado<Vec<T>> {
        let rb =
            self.peticion(metodo, &format!("rest/{tabla}"), ctx).query(consulta).header("Prefer", "return=representation").json(&cuerpo);
        self.ejecutar(rb, ctx).await
    }

    /// DELETE devolviendo las filas borradas. Si la RLS no deja ver la
    /// fila, PostgREST borra 0 filas sin error: por eso devolvemos lo
    /// borrado y el repositorio decide si eso es "no encontrado".
    pub(crate) async fn borrar<T: DeserializeOwned>(&self, ctx: &Contexto, tabla: &str, consulta: &[(&str, String)]) -> Resultado<Vec<T>> {
        let rb = self.peticion(Method::DELETE, &format!("rest/{tabla}"), ctx).query(consulta).header("Prefer", "return=representation");
        self.ejecutar(rb, ctx).await
    }
}
