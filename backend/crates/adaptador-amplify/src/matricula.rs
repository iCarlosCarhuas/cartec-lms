//! Matrícula por grupos (migración 23): cada operación es una función de
//! la base, que revisa rol y reglas con la RLS de quien llama.

use async_trait::async_trait;
use serde_json::Value;

use aplicacion::puertos::{Contexto, OpMatricula, RepositorioMatricula};
use dominio::Resultado;

use crate::cliente::ClienteAmplify;

#[async_trait]
impl RepositorioMatricula for ClienteAmplify {
    async fn llamar(&self, ctx: &Contexto, op: OpMatricula, args: Value) -> Resultado<Value> {
        // Las que no devuelven nada (void) responden vacío o null.
        let v: Option<Value> = self.rpc(ctx, op.funcion(), args).await?;
        Ok(v.unwrap_or(Value::Null))
    }
}
