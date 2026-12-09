# Reporte Técnico: Implementación de Replicación Maestro–Esclavo en MariaDB

## Portada

- **Institución:** ITMA II
- **Asignatura:** Fundamentos en ING. de Software
- **Nombre de la práctica:** Replicación de Bases de Datos (Arquitectura Maestro–Esclavo)
- **Integrantes:** Franco Molina Javier
Castañeda Mesa Kevin
- **Fecha:** 09/12/2026
- **Repositorio:** https://github.com/Javiery20/Practica_Replicacion.git

---

## Introducción

La replicación de bases de datos es un pilar fundamental en la administración moderna de sistemas de información, ya que permite copiar y mantener sincronizados los datos de un servidor origen hacia uno o más servidores destino. En entornos productivos o de laboratorio, contar con una réplica mejora la disponibilidad de lectura, facilita la generación de respaldos sin bloquear la operación principal y ofrece un respaldo cercano ante fallos en el nodo primario.

En este reporte se documenta la implementación y validación de una arquitectura de replicación **Maestro–Esclavo** (primario–réplica) utilizando **MariaDB**, cubriendo desde la preparación de archivos de configuración y permisos de red hasta las pruebas CRUD, el control de replicación y el diagnóstico de errores reales.

---

## Objetivos

### Objetivo general

Configurar, verificar y validar un entorno de replicación unidireccional **Maestro–Esclavo** en MariaDB entre dos servidores, comprobando la propagación de cambios y documentando el diagnóstico de incidencias técnicas.

### Objetivos específicos

1. Configurar los parámetros de red, identificación de nodos, registro binario (`log_bin`) y registro de retransmisión (`relay_log`) en ambos servidores.
2. Habilitar un usuario dedicado de replicación con los privilegios adecuados y verificar la conectividad de red en el puerto `3306`.
3. Enlazar el servidor esclavo al maestro a partir del archivo y posición del log binario y confirmar que los hilos de replicación (`Slave_IO_Running` y `Slave_SQL_Running`) operen correctamente.
4. Ejecutar pruebas de creación de esquema, inserción, actualización, eliminación y pausa/reanudación de la replicación, contrastando el comportamiento entre el Maestro y el Esclavo.
5. Identificar, diagnosticar y resolver errores comunes de conexión, permisos y existencia de tablas durante la puesta en marcha.

---

## Marco teórico

### Definición y funcionamiento

La replicación en MariaDB consiste en copiar eventos de cambios de datos y estructura desde un servidor **Maestro** hacia uno o más servidores **Esclavos**. El Maestro registra las modificaciones en su registro binario (**binary log**), mientras que el Esclavo utiliza un hilo de E/S (**I/O thread**) para leer esos eventos y guardarlos en su propio **relay log**, y un hilo SQL (**SQL thread**) para ejecutarlos localmente y mantener su base de datos al día.

### Ventajas

- **Separación de cargas:** Las consultas de lectura o reportes pueden dirigirse al Esclavo para reducir la carga sobre el Maestro.
- **Respaldos menos invasivos:** Se pueden realizar copias de seguridad en el nodo réplica sin interrumpir directamente las escrituras del Maestro.
- **Tolerancia a fallos y contingencia:** Se conserva una copia actualizada de los datos en otro nodo ante eventualidades en el servidor principal.

### Desventajas

- **Latencia de replicación:** Al ser un proceso asíncrono en la configuración estándar, puede existir un breve desfase temporal entre la escritura en el Maestro y su aplicación en el Esclavo.
- **Dependencia del enlace:** Si el Esclavo pierde conectividad o se detiene su replicación, acumulará eventos pendientes hasta sincronizarse nuevamente.
- **Riesgo de divergencia si se escribe en el Esclavo:** Alterar manualmente datos en un esclavo de solo lectura lógica puede generar inconsistencias respecto al maestro.

### Aplicaciones

- Entornos de lectura intensiva (reportes, consultas analíticas, sistemas web con alto tráfico de consulta).
- Nodos de respaldo en caliente o entornos de pruebas derivados de una copia sincronizada.
- Prácticas académicas y laboratorios de alta disponibilidad y continuidad operativa.

---

## Topología

### Diagrama de la arquitectura Maestro–Esclavo

```text
+-----------------------------------+          Flujo unidireccional          +-----------------------------------+
|          SERVIDOR A               |          (Binlog -> Relay Log)         |          SERVIDOR B               |
|       Maestro / Primario          | =====================================> |        Esclavo / Réplica          |
|                                   |            Puerto TCP: 3306            |                                   |
|  IP: 192.168.0.23                 |                                        |  IP: 192.168.0.22                 |
|  server_id = 1                    |                                        |  server_id = 2                    |
|  bind-address = 0.0.0.0           |                                        |  relay_log = relay-bin            |
|  log_bin = mysql-bin              |                                        |                                   |
|  binlog_format = ROW              |                                        |                                   |
+-----------------------------------+                                        +-----------------------------------+
        |                                                                               |
        | Escrituras y cambios (DDL/DML)                                                | Lecturas y verificación
        v                                                                               v
  Base de datos: laboratorio_replica                                             Base de datos: laboratorio_replica
  Tabla: alumnos                                                                Tabla: alumnos
```

### Parámetros de red y replicación

| Elemento | Servidor A (Maestro) | Servidor B (Esclavo) |
|---|---|---|
| **Rol** | Maestro / Primario | Esclavo / Réplica |
| **Dirección IP** | `192.168.0.23` | `192.168.0.22` |
| **Puerto** | `3306` | `3306` |
| **Identificador (`server_id`)** | `1` | `2` |
| **Base de datos replicada** | `laboratorio_replica` (tabla `alumnos`) | `laboratorio_replica` (tabla `alumnos`) |
| **Sentido del flujo** | Origen de eventos (`log_bin`) | Destino de eventos (`relay_log`) |

### Unidireccionalidad y operaciones permitidas

La replicación configurada es **unidireccional** (del Maestro `192.168.0.23` hacia el Esclavo `192.168.0.22`): el Maestro escribe sus cambios en el registro binario y el Esclavo los consume y aplica.

- **En el Servidor A (Maestro):** Se realizan las operaciones de escritura y estructura (`CREATE`, `INSERT`, `UPDATE`, `DELETE`), además de consultas de verificación.
- **En el Servidor B (Esclavo):** Su función principal es recibir y aplicar los eventos replicados y servir consultas de lectura (`SELECT`) para comprobar la sincronización (evitando modificaciones directas que rompan la consistencia con el Maestro).

---

## Requisitos

- **Hardware:** Dos equipos o máquinas virtuales con recursos suficientes para ejecutar un sistema operativo Linux y el demonio de MariaDB en red local.
- **Sistema operativo:** Distribuciones Linux compatibles con MariaDB (en la práctica se observa entorno Linux tipo Mint/Debian en los nodos).
- **Motor de base de datos:** MariaDB Server y cliente `mariadb` / `mysql` configurados en el puerto `3306`.
- **Conectividad:** Ambos nodos conectados a la misma red local (`192.168.0.x`), con direccionamiento IP asignado (`192.168.0.23` para el Maestro y `192.168.0.22` para el Esclavo) y acceso habilitado al puerto `3306` sin bloqueos de red o firewall.

---

## Instalación y configuración

### 1. Inspección de archivos de configuración y red

Se revisaron los archivos de configuración de MariaDB en el directorio `/etc/mysql/mariadb.conf.d/`, identificando `50-server.cnf` como el archivo principal donde se definen los parámetros del servidor, así como las direcciones IP asignadas a cada equipo.

| Captura | Descripción | Enlace en GitHub |
|---|---|---|
| `A1.png` | Archivos de configuración en `/etc/mysql/mariadb.conf.d/` (Maestro) | ![Evidencia A1 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/A1.png?raw=true)configuracion/A1.png |
| `A2.png` | Encabezado de `50-server.cnf` en el Maestro | ![Evidencia A2 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/A2.png?raw=true)|
| `A3.png` | Estado inicial de `bind-address` (`127.0.0.1`) en el Maestro | ![Evidencia A3 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/A3.png?raw=true)|
| `A4.png` | Ajuste de `bind-address` a `0.0.0.0` para aceptar conexiones remotas | ![Evidencia A4 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/A4.png?raw=true) |
| `A13.png` | Verificación de IP del Servidor A (`192.168.0.23`) | ![Evidencia A13 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/A13.png?raw=true)|
| `B12.png` | Verificación de IP del Servidor B (`192.168.0.22`) | ![Evidencia B12 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/B12.png?raw=true) |

### 2. Configuración del Servidor A (Maestro)

En el archivo de configuración del Maestro (respaldado en `Configuracion/servidor_A.cnf`) se establecieron los siguientes parámetros bajo `[mysqld]`:

```ini
[mysqld]
bind-address = 0.0.0.0
server_id = 1
log_bin = mysql-bin
binlog_format = ROW
```

- `bind-address = 0.0.0.0`: Permite escuchar conexiones entrantes en todas las interfaces de red disponibles.
- `server_id = 1`: Asigna el identificador único `1` al servidor maestro.
- `log_bin = mysql-bin`: Activa el registro binario con el prefijo `mysql-bin`.
- `binlog_format = ROW`: Registra los cambios a nivel de fila para mayor precisión en la replicación.

Tras guardar los cambios, se reinició y verificó el servicio de MariaDB, consultando variables y el estado del log binario (`SHOW MASTER STATUS`).

| Captura | Descripción | Enlace en GitHub |
|---|---|---|
| `A5.png` | Parámetros `server_id=1`, `log_bin` y `binlog_format=ROW` en el Maestro | ![Evidencia A5 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/A5.png?raw=true)|
| `A6.png` | Reinicio y estado activo del servicio MariaDB en el Maestro | ![Evidencia A6 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/A6.png?raw=true)|
| `A7.png` | Consulta de variables de replicación en el Maestro (`SHOW VARIABLES LIKE`) | ![Evidencia A7 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/A7.png?raw=true)|
| `A8.png` | Posición y archivo del log binario con `SHOW MASTER STATUS` |![Evidencia A8 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/A8.png?raw=true)|

### 3. Creación del usuario de replicación y permisos

En el Maestro se creó el usuario `'replicador'@'192.168.0.22'`, se le otorgó el privilegio `REPLICATION SLAVE ON *.*` y se aplicaron los cambios de privilegios con `FLUSH PRIVILEGES;`. La contraseña real se ocultó en la evidencia por seguridad.

| Captura | Descripción | Enlace en GitHub |
|---|---|---|
| `A9.png` | Creación de usuario `replicador`, asignación de `REPLICATION SLAVE` y `FLUSH PRIVILEGES` (contraseña censurada) | ![Evidencia A9 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/A9.png?raw=true)|

### 4. Configuración del Servidor B (Esclavo)

En el servidor esclavo (respaldado en `Configuracion/servidor_B.cnf`) se configuraron:

```ini
[mysqld]
server_id = 2
relay_log = relay-bin
```

- `server_id = 2`: Identificador único del esclavo, distinto al del maestro (`1`).
- `relay_log = relay-bin`: Define el prefijo de los archivos relay log donde se almacenan los eventos recibidos.

| Captura | Descripción | Enlace en GitHub |
|---|---|---|
| `B1.png` | Configuración de `server_id=2` y `relay_log` en el Esclavo | ![Evidencia B1 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/B1.png?raw=true) |
| `B2.png` | Verificación de variables `server_id` y `relay_log` en el Esclavo | ![Evidencia B2 - Configuración](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/configuracion/B2.png?raw=true)
---

## Implementación

### Enlace del Esclavo con el Maestro (`CHANGE MASTER TO`)

Desde el cliente MariaDB del Servidor B (`192.168.0.22`) se configuró el enlace hacia el Servidor A (`192.168.0.23`) en el puerto `3306` utilizando el usuario `'replicador'`, el archivo de log binario y la posición correspondiente (`MASTER_LOG_FILE` y `MASTER_LOG_POS`). Posteriormente se inició la replicación con `START SLAVE;` y se comprobó su estado con `SHOW SLAVE STATUS\G`.

```sql
CHANGE MASTER TO
    MASTER_HOST='192.168.0.23',
    MASTER_PORT=3306,
    MASTER_USER='replicador',
    MASTER_PASSWORD='********',
    MASTER_LOG_FILE='mysql-bin.000002',
    MASTER_LOG_POS=955;

START SLAVE;
SHOW SLAVE STATUS\G
```

| Captura | Descripción | Enlace en GitHub |
|---|---|---|
| `B3.png` | Comando `CHANGE MASTER TO` en el Esclavo (contraseña censurada) | ![Evidencia B3 - Replicación](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/replicacion/B3.png?raw=true)|
| `B4.png` | Inicio de la replicación con `START SLAVE` | ![Evidencia B3 - Replicación](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/replicacion/B4.png?raw=true)|
| `B5.png` | Estado de replicación operativo con `SHOW SLAVE STATUS\G` | ![Evidencia B3 - Replicación](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/replicacion/B5.png?raw=true)|
| `B11.png` | Verificación posterior del estado de replicación en el Esclavo | ![Evidencia B3 - Replicación](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/replicacion/B11.png?raw=true)|

### Scripts SQL del proyecto

Los scripts utilizados se encuentran en `Scripts_SQL/`:

- `Scripts_SQL/creacion_bd.sql`: Crea el usuario de replicación (con contraseña sanitizada), asigna permisos, ejecuta `FLUSH PRIVILEGES;`, crea la base `laboratorio_replica` y define la tabla `alumnos` (`id`, `nombre`, `grupo`).
- `Scripts_SQL/datos_prueba.sql`: Inserta los registros iniciales y el registro adicional (`María Torres`, grupo `'C'`).
- `Scripts_SQL/pruebas_replicacion.sql`: Ejecuta consultas `SELECT`, borrado (`DELETE`) del registro con `id = 2` y actualización (`UPDATE`) del grupo a `'B'` para `id = 3`.

---

## Pruebas

A continuación se documentan las pruebas realizadas para validar el funcionamiento de la replicación:

### Prueba 1: Creación de base de datos y tabla en el Maestro y verificación en el Esclavo

- **Procedimiento:** En el Maestro se creó la base de datos `laboratorio_replica` y la tabla `alumnos`, verificando en el Esclavo la aparición de la base de datos mediante `SHOW DATABASES;`.
- **Resultado esperado:** Que `laboratorio_replica` y su estructura existan en el Esclavo tras replicarse los eventos DDL.
- **Resultado obtenido:** La base de datos `laboratorio_replica` se reflejó correctamente en el Esclavo.
- **Evidencias:**
  - `A10.png`:![Evidencia A10 - Pruebas](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/pruebas/A10.png?raw=true)
  - `B6.png`: ![Evidencia B6 - Pruebas](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/pruebas/B6.png?raw=true)
### Prueba 2: Inserción de registros en el Maestro y verificación en el Esclavo

- **Procedimiento:** Se insertaron registros iniciales en `alumnos` y posteriormente se agregó un nuevo registro (`María Torres`, grupo `'C'`), consultando la tabla en el Esclavo con `SELECT * FROM laboratorio_replica.alumnos;`.
- **Resultado esperado:** Que todos los registros insertados en el Maestro aparezcan en el Esclavo.
- **Resultado obtenido:** Los registros insertados (incluyendo el registro 3) se replicaron y visualizaron en el Esclavo.
- **Evidencias:**
  - `A11.png`: ![Evidencia A11 - Pruebas](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/pruebas/A11.png?raw=true)
  - `B7.png`: ![Evidencia B7 - Pruebas](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/pruebas/B7.png?raw=true)

### Prueba 3: Eliminación de registros (`DELETE`) y control de replicación

- **Procedimiento:** Se detuvo temporalmente la replicación en el Esclavo (`STOP SLAVE;`), se eliminó el registro con `id = 2` en el Maestro (`DELETE FROM laboratorio_replica.alumnos WHERE id = 2;`), se reanudó la replicación (`START SLAVE;`) y se consultó la tabla en el Esclavo.
- **Resultado esperado:** Que el borrado no se aplique mientras la replicación está detenida y que se sincronice al reanudarla.
- **Resultado obtenido:** Al reanudar la replicación, el registro con `id = 2` quedó eliminado en el Esclavo y el estado se verificó nuevamente.
- **Evidencias:**
  - `A12.png`:![Evidencia A12 - Pruebas](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/pruebas/A12.png?raw=true)
  - `B8.png`: ![Evidencia B8 - Pruebas](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/pruebas/B8.png?raw=true)
  - `B9.png`: ![Evidencia B9 - Pruebas](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/pruebas/B9.png?raw=true)

### Prueba 4: Actualización de registros (`UPDATE`) y sincronización

- **Procedimiento:** En el Maestro se actualizó el campo `grupo` a `'B'` para el registro con `id = 3` (`UPDATE laboratorio_replica.alumnos SET grupo = 'B' WHERE id = 3;`) y se comprobó el resultado en el Esclavo.
- **Resultado esperado:** Que el registro con `id = 3` muestre el grupo `'B'` en el Esclavo.
- **Resultado obtenido:** El cambio se replicó correctamente y se confirmó mediante `SELECT` en el Esclavo.
- **Evidencia:**
  - `B10.png`: ![Evidencia B10 - Pruebas](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/pruebas/B10.png?raw=true)

---

## Diagnóstico

Durante la implementación se presentaron los siguientes incidentes y se aplicaron sus respectivas soluciones:

### 1. Error de conexión (`Last_IO_Errno: 2003` — `Connection refused`)

- **Problema / Error:** `error connecting to master 'replicador@192.168.0.23:3306' ... Can't connect to server on '192.168.0.23' (111 "Connection refused")`.
- **Causa:** El servidor maestro tenía restringida la escucha de red o el servicio no aceptaba conexiones remotas en el puerto `3306` desde el esclavo.
- **Solución aplicada:** Se configuró `bind-address = 0.0.0.0` en el Maestro y se reinició el servicio MariaDB para habilitar las conexiones remotas.
- **Evidencia:** `E1.png`
![Evidencia E2](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/diagnostico/E1.png?raw=true)
### 2. Host no permitido (`Last_IO_Errno: 1130` — `Host '192.168.0.22' is not allowed to connect to this MariaDB server`)

- **Problema / Error:** `Host '192.168.0.22' is not allowed to connect to this MariaDB server`.
- **Causa:** Restricción de acceso por host para la cuenta de replicación en el servidor MariaDB.
- **Solución aplicada:** Se aseguró la existencia y permisos del usuario `'replicador'@'192.168.0.22'` con privilegio `REPLICATION SLAVE` y se ejecutó `FLUSH PRIVILEGES;`.
- **Evidencia:** `E2.png`
![Evidencia E2](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/diagnostico/E2.png?raw=true)

### 3. Tabla inexistente al consultar (`ERROR 1146 (42S02): Table 'laboratorio_replica.alumnos' doesn't exist`)

- **Problema / Error:** `ERROR 1146 (42S02): Table 'laboratorio_replica.alumnos' doesn't exist` al ejecutar una consulta `SELECT` sobre `laboratorio_replica.alumnos`.
- **Causa:** Se intentó consultar la tabla antes de que existiera o se completara la creación de la estructura en la base de datos consultada.
- **Solución aplicada:** Se verificó la creación de `laboratorio_replica` y la tabla `alumnos` en el Maestro y la sincronización en el Esclavo antes de repetir la consulta.
- **Evidencia:** `E3.png` 
![Evidencia E2](https://github.com/Javiery20/Practica_Replicacion/blob/main/Practica_Replicacion/Evidencias/diagnostico/E3.png?raw=true)

---

## Conclusiones

La implementación de la replicación Maestro–Esclavo en MariaDB permitió comprobar cómo el registro binario (`log_bin`) y el `relay_log` mantienen sincronizado un servidor réplica a partir de los cambios generados en el servidor maestro. Asimismo, las pruebas con `INSERT`, `UPDATE`, `DELETE` y la detención/reanudación del enlace evidenciaron el comportamiento unidireccional del flujo de datos.

Finalmente, el diagnóstico de los errores `2003`, `1130` y `1146` reforzó la importancia de revisar parámetros de red (`bind-address`), permisos de usuario por host y el orden de creación y sincronización de los objetos de base de datos. *(También puedes complementar este apartado en `Conclusiones.md` con tus reflexiones finales del equipo).*

---

## Referencias

- MariaDB Foundation. *Replication Overview*. Disponible en: https://mariadb.com/docs/server/ha-and-performance/standard-replication/replication-overview
- MariaDB Foundation. *Setting Up Replication*. Disponible en: https://mariadb.com/docs/server/ha-and-performance/standard-replication/setting-up-replication
- MariaDB Foundation. *Standard Replication*. Disponible en: https://mariadb.com/docs/server/ha-and-performance/standard-replication