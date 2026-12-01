<!--
Título: formal, de hasta 72 caracteres y sin punto final.
Ejemplo: «Hito 1: acceso al SMC, lectura de batería y puerta de hardware».
Se completan todas las secciones. Si una no aplica, se escribe «No aplica» y el motivo.
Guía completa: CONTRIBUTING.md, sección 5.
-->

## Resumen

<!-- De dos a cuatro oraciones: qué entrega este PR y por qué es necesario. -->

## Contexto

- **Diseño:** `docs/superpowers/specs/2026-11-24-tope-design.md`, sección …
- **Plan:** `docs/superpowers/plans/2026-11-30-tope.md`, tareas …
- **Depende de:** #… <!-- o «Ninguno» -->

## Cambios

<!-- Un punto por cambio, agrupados por componente, con el archivo principal de cada uno. -->

## Decisiones y desviaciones del plan

<!-- Cada decisión que el plan no fijaba y cada desviación del plan, con su motivo y lo que costaría si resultara equivocada. Si no hubo, «Ninguna». -->

## Pruebas

### Automáticas

<!-- Comando y resultado exacto. Ejemplo: `swift test`: 24 pruebas, 0 fallas. -->

### En hardware

<!-- Pasos ejecutados y resultado observado en cada uno, con el valor final de CHIE. Sin volcados de ioreg, porque incluyen números de serie. -->

## Riesgos y reversión

<!-- Qué podría salir mal en la Mac con este cambio y cómo se revierte; por ejemplo, `sudo tope rescate`. -->

## Cómo verificar

<!-- Pasos para que quien revisa reproduzca las pruebas. -->

## Lista de verificación

- [ ] `swift build` no da advertencias nuevas y `swift test` está en verde.
- [ ] Todo lo `public` tiene comentario de documentación (`///`), y lo no obvio explica su porqué.
- [ ] Los commits siguen el formato de `CONTRIBUTING.md`, y cada uno compila con las pruebas en verde.
- [ ] Tras las pruebas en hardware, la Mac quedó con `CHIE = 00` y `SleepDisabled = 0`.
- [ ] El `README.md` refleja todo cambio visible para quien usa `tope`.
- [ ] Ni el diff ni esta descripción contienen secretos, datos personales ni números de serie.
