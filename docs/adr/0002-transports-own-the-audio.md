# El audio nunca cruza IPC; los transports declaran capacidades

## Contexto

Hay cuatro formas de obtener audio (archivo local, URL directa, stream extraído, SDK con DRM) con garantías incompatibles. Dos ideas tentadoras se descartaron: mover los transports a procesos plugins (libertad total, pero samples por pipe = latencia, sin hog mode, sin bit-perfect) y esconder las diferencias detrás de una interfaz "uniforme" (la UI miente: promete EQ donde no lo hay).

## Decisión

Todo `Transport` produce audio en proceso y declara un `TransportCapabilities`. Cualquier operación no declarada **lanza** `TransportError.unsupported`; nunca es un no-op silencioso. La UI construye controles y el panel de fuentes a partir de esas capacidades, no de una tabla por provider.

Los transports no son extensibles por plugins en V1: quedan first-party detrás de un protocolo.

## Consecuencias

- Un plugin no puede aportar reproducción; sí puede aportar fuentes.
- La suite de conformidad es obligatoria: es la única forma de que el panel de capacidades diga la verdad.
- `isBitPerfect` se reporta por sesión, según lo que el dispositivo realmente aceptó.
