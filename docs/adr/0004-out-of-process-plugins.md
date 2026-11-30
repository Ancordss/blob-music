# Plugins out-of-process con permisos explícitos

## Contexto

El usuario quiere poder agregar providers y modificar la app. Cargar código de terceros in-process (dylibs o JavaScriptCore) obliga a debilitar el hardened runtime, permite que un plugin tumbe o espíe la app, y ata la ABI al layout de memoria de Swift. A la vez, la mayoría de providers nuevos son solo "un endpoint HTTP con un mapeo", que no necesita código.

## Decisión

Dos niveles. Manifiestos declarativos (JSON con URL, query y JSONPath) para providers con API. Scripts out-of-process (JSON-RPC por stdio, JS o cualquier lenguaje) para lógica real. Los plugins **no tienen red propia**: toda petición pasa por el host vía `net.get`, que aplica una allowlist de hosts; las credenciales las entrega el host solo con un grant previo, y el acceso a disco queda en `plugins/<id>`.

## Consecuencias

- Un plugin roto no tumba la app: crash o timeout → `SIGKILL`, provider a `degraded` por la sesión.
- Se paga el costo de un protocolo versionado para siempre; la ABI se documenta cuando estabilice, no antes.
- Un plugin con grant de credenciales es tan peligroso como el usuario permita: el grant es explícito, revocable y visible en la UI.
