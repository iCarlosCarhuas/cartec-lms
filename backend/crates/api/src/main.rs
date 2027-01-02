//! Punto de entrada. Aquí se "enchufan" los adaptadores a los puertos
//! (composition root): es el ÚNICO lugar que sabe que usamos Amplify.

use std::sync::Arc;

use adaptador_amplify::{ClienteAmplify, ConfigAmplify, NotificadorRegistro};
use adaptador_s3::{AlmacenS3, ConfigAlmacen};
use aplicacion::puertos::AlmacenArchivos;
use aplicacion::{AlmacenNoConfigurado, Lms};
use tracing_subscriber::EnvFilter;

mod dto;
mod error;
mod rutas;
mod sesion;

type Fallo = Box<dyn std::error::Error + Send + Sync>;

#[tokio::main]
async fn main() -> Result<(), Fallo> {
    tracing_subscriber::fmt()
        .json()
        .with_env_filter(EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("info")))
        .with_current_span(false)
        .init();

    let cfg = ConfigAmplify::desde_entorno()?;
    let amplify = Arc::new(ClienteAmplify::nuevo(cfg)?);
    // Sin MATERIALES_BUCKET la API funciona igual; solo los materiales
    // responden "no disponible". Así se puede desplegar por partes.
    let almacen: Arc<dyn AlmacenArchivos> = match ConfigAlmacen::desde_entorno() {
        Some(c) => Arc::new(AlmacenS3::nuevo(c).await?),
        None => {
            tracing::warn!("MATERIALES_BUCKET vacío: materiales desactivados");
            Arc::new(AlmacenNoConfigurado)
        }
    };
    let lms = Lms {
        identidad: amplify.clone(),
        acceso: amplify.clone(),
        catalogo: amplify.clone(),
        aprendizaje: amplify.clone(),
        evaluaciones: amplify.clone(),
        gestion: amplify.clone(),
        materiales: amplify.clone(),
        ejercicios: amplify.clone(),
        cursos: amplify.clone(),
        pedidos: amplify.clone(),
        matricula: amplify.clone(),
        cuenta: amplify,
        almacen,
        notificador: Arc::new(NotificadorRegistro),
        // Sin proveedor de IA (no hay costo). Para activarlo hace falta el
        // sí de la academia y un cupo en la base: ver docs/ARQUITECTURA.md.
        generador: Arc::new(aplicacion::puertos::GeneradorApagado),
    };
    let app = rutas::router(lms, rutas::origenes_cors_desde_entorno());

    if std::env::var("AWS_LAMBDA_RUNTIME_API").is_ok() {
        // En Lambda: la Function URL entrega cada petición HTTP al router.
        lambda_http::run(app).await
    } else {
        let puerto: u16 = std::env::var("PUERTO").ok().and_then(|p| p.parse().ok()).unwrap_or(8080);
        let escucha = tokio::net::TcpListener::bind(("127.0.0.1", puerto)).await?;
        tracing::info!(puerto, "API local escuchando en http://127.0.0.1:{puerto}");
        axum::serve(escucha, app)
            .with_graceful_shutdown(async {
                let _ = tokio::signal::ctrl_c().await;
            })
            .await?;
        Ok(())
    }
}
