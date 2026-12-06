# Informe: postmortem del pipeline CI/CD de ShopNova API y transición hacia MLOps

- **Autores:** Rigo Rosero Castillo, Jharvey Leonardo Valderrama Sepulveda
- **Materia:** Fundamentos de DevOps, Unidad 3
- **Programa:** Maestría en Ingeniería de Software, Universidad de La Sabana
- **Repositorio del caso:** https://github.com/Rigo9119/shopnova-api

| Rol | Responsable |
| --- | --- |
| Análisis técnico e implementación | Rigo Rosero Castillo |
| Investigación y redacción | Jharvey Leonardo Valderrama Sepulveda |
| Edición y revisión | Ambos |

## 1. Contexto del caso

ShopNova API es la API de catálogo de un e-commerce ficticio.
Su pipeline integra GitHub Actions, Jenkins, Kubernetes, SonarQube, Snyk, Prometheus y Grafana.
Este postmortem analiza los incidentes reales de esa implementación.
Sigue la práctica de postmortem sin culpables, que SRE y DevOps comparten para contrarrestar "reacciones poco útiles cargadas de adrenalina" (Murphy et al., 2018).

## 2. Postmortem

### 2.1 Línea de tiempo de incidentes

| # | Incidente | Detección | Causa raíz | Resolución |
| --- | --- | --- | --- | --- |
| 1 | Builds #1 a #3 de Jenkins fallidos | Log del stage en rojo | Rama `master` en el job y token de Docker Hub inválido | Rama `main` y nuevo token con permisos de escritura |
| 2 | SonarQube rechaza el análisis | Error del scanner | Node.js 20 llegó a fin de vida y el analizador lo rechaza | Migración a Node.js 24 LTS |
| 3 | 38 vulnerabilidades en la imagen (2 críticas, 28 altas) | Snyk en el pull request | `npm` incluido en la imagen base `node:24-alpine` | Quitar `npm` de la imagen final; nuevo análisis con 0 hallazgos |
| 4 | Paneles de CPU y memoria vacíos en Grafana | Revisión visual del dashboard | El kubelet de OrbStack no publica métricas en `/metrics/cadvisor` | Activar `/metrics/resource` en la configuración del chart |

### 2.2 ¿Qué salió bien?

- **El pipeline detectó los problemas antes de producción.**
  Las 38 vulnerabilidades aparecieron en el pull request, no en el clúster, y la corrección se verificó en el mismo flujo.
- **Cada fallo dejó evidencia.**
  Logs, reportes SARIF y métricas permitieron diagnosticar sin suposiciones.
- **El despliegue es recuperable.**
  Un rollout fallido ejecuta `kubectl rollout undo` automáticamente.
  Esto refleja el principio "los accidentes son normales": es más rentable "acelerar la recuperación que prevenir accidentes" (Murphy et al., 2018).

### 2.3 ¿Qué salió mal?

- **La configuración falló más que el código.**
  Ningún incidente vino de la lógica de la aplicación.
- **Un análisis informativo no protege.**
  El análisis de la imagen no bloqueaba el pipeline, así que una imagen con vulnerabilidades críticas se construyó en CI.
- **El monitoreo se validó tarde.**
  Nadie verificó que cada panel recibiera datos hasta tomar las evidencias.

### 2.4 ¿Qué aprendimos?

- **Medir el sistema de medición.**
  "La medición es absolutamente clave" para DevOps y SRE (Murphy et al., 2018), pero un panel vacío es peor que no tener panel, porque da una falsa sensación de control.
- **La estandarización reduce la fricción.**
  Spotify reemplazó más de 200 servidores Jenkins independientes por un CI/CD centralizado y redujo de 14 días a menos de 5 minutos la creación de un servicio nuevo (Jernström & Palmer, 2020).
  A menor escala vivimos lo mismo: cada herramienta configurada a mano fue una fuente de error.
- **Lo heredado también es superficie de ataque.**
  SonarQube no encontró problemas en el código propio, pero Snyk sí los encontró en la imagen base y en la imagen de Jenkins.

### 2.5 ¿Qué podemos mejorar?

| Acción | Prioridad |
| --- | --- |
| Convertir el análisis de la imagen en puerta de calidad para vulnerabilidades críticas | Alta |
| Agregar una prueba automática que confirme que cada panel del dashboard recibe datos | Media |
| Fijar versiones (acciones por SHA, imágenes por digest) y verificar checksums | Media |
| Crear una plantilla de servicio (un "golden path") con pipeline, monitoreo y seguridad ya integrados | Media |

## 3. De DevOps a MLOps

### 3.1 ¿Qué es MLOps y en qué se diferencia?

MLOps aplica las prácticas de DevOps al ciclo de vida de los modelos de machine learning.
Si DevOps es la filosofía y SRE una implementación concreta ("class SRE implements interface DevOps", Murphy et al., 2018), MLOps puede verse como otra implementación, especializada en sistemas cuyo comportamiento depende de los datos.
La diferencia central es qué se versiona y qué se prueba: en DevOps el artefacto es el código; en MLOps son el código, los datos y el modelo entrenado.
Además, el modelo es la parte menor: "solo una pequeña fracción de los sistemas de ML reales está compuesta por código de ML" (Sculley et al., 2015, p. 2497); el resto es infraestructura, justo lo que un pipeline DevOps ya automatiza.

### 3.2 Nuevos retos

- **Degradación silenciosa:** un modelo puede empeorar sin cambios en el código cuando cambian los datos (data drift); por eso las pruebas "no son suficientes" y se requiere monitoreo en vivo (Sculley et al., 2015).
- **Dependencias de datos:** "cambiar cualquier cosa cambia todo" (principio CACE), y a diferencia del código no hay compiladores que detecten estas dependencias (Sculley et al., 2015).
- **Pruebas no deterministas:** hay que validar los datos y evaluar precisión y sesgo frente a umbrales.

### 3.3 Cómo se adapta el pipeline

Un modelo de recomendación de productos para ShopNova necesitaría:

| Etapa en ShopNova (DevOps) | Equivalente en MLOps |
| --- | --- |
| Lint y pruebas unitarias | Validación de esquema y calidad de los datos |
| Build de la imagen | Entrenamiento del modelo con datos versionados |
| Quality Gate de SonarQube | Evaluación del modelo frente a métricas mínimas |
| Push a Docker Hub | Registro del modelo con su linaje |
| Despliegue con rollback | Despliegue gradual (canary o shadow) |
| Alertas de latencia y errores | Alertas de drift que disparan un reentrenamiento |

El pipeline deja de ser lineal: el monitoreo se cierra en un ciclo que vuelve al entrenamiento.
Es la entrega continua de Humble y Farley (2010) extendida a un artefacto que envejece aunque nadie lo modifique.

### 3.4 Herramientas emergentes

- **DVC:** versiona datos y modelos junto al código en Git.
- **MLflow:** registra experimentos, métricas y versiones de modelos.
- **Kubeflow:** orquesta pipelines de entrenamiento y despliegue sobre Kubernetes, el mismo orquestador que usa ShopNova.
- **KServe:** sirve modelos como servicios en Kubernetes, con despliegue gradual.
- **Evidently:** mide el drift de datos y de predicciones en producción.

La figura 1 resume esta transición.

![Figura 1. Mapa conceptual de la transición DevOps → MLOps](mapa-devops-mlops.png)

*Figura 1.* Mapa conceptual de la transición DevOps → MLOps a partir del pipeline de ShopNova. Elaboración propia.

## 4. Conclusión

El pipeline de ShopNova cumplió su función principal: hizo visibles los problemas antes de producción.
Sus fallos fueron de configuración y validación: DevOps es tanto cultura y verificación como herramientas.
Llevar estas prácticas a MLOps no exige empezar de cero, sino ampliar lo que se versiona, se prueba y se monitorea para incluir los datos y los modelos.

## Referencias

Beyer, B., Murphy, N. R., Rensin, D. K., Kawahara, K., & Thorne, S. (Eds.). (2018). *The site reliability workbook: Practical ways to implement SRE*. O'Reilly Media.

Humble, J., & Farley, D. (2010). *Continuous delivery: Reliable software releases through build, test, and deployment automation*. Addison-Wesley Professional.

Jernström, M., & Palmer, J. (2020, 27 de agosto). *How we improved developer productivity for our DevOps teams*. Spotify Engineering. https://engineering.atspotify.com/2020/08/how-we-improved-developer-productivity-for-our-devops-teams/

Murphy, N. R., Fong-Jones, L., Beyer, B., Underwood, T., Nolan, L., & Rensin, D. (2018). How SRE relates to DevOps. En B. Beyer, N. R. Murphy, D. K. Rensin, K. Kawahara, & S. Thorne (Eds.), *The site reliability workbook: Practical ways to implement SRE*. O'Reilly Media. https://sre.google/workbook/how-sre-relates/

Sculley, D., Holt, G., Golovin, D., Davydov, E., Phillips, T., Ebner, D., Chaudhary, V., Young, M., Crespo, J.-F., & Dennison, D. (2015). Hidden technical debt in machine learning systems. En *Advances in Neural Information Processing Systems 28* (pp. 2494-2502). https://papers.nips.cc/paper/2015/hash/86df7dcfd896fcaf2674f757a2463eba-Abstract.html
