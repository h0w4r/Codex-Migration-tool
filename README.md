# Migrador de configuración global de Codex App para Windows

Migrador portátil para exportar y restaurar la configuración global de **Codex CLI** y **Codex App** entre equipos Windows.

Está pensado para usuarios que ya tienen su entorno Codex configurado en una PC y quieren replicarlo en otra máquina sin reconstruir manualmente MCPs, skills, plugins, herramientas locales y configuración global.

> No tiene un nombre de producto propio. Es simplemente un migrador de configuración global de Codex App/CLI para Windows.

---

## ¿Qué hace?

El script `codex-migrator.ps1` tiene dos modos:

| Modo | Uso | Descripción |
|---|---|---|
| `importar` | Equipo origen | Detecta configuración de Codex, MCPs, skills, plugins y herramientas locales. Genera un bundle `.zip`. |
| `instalar` | Equipo destino | Restaura el bundle, instala Codex App/CLI si faltan y reescribe rutas para el nuevo equipo. |

El flujo típico es:

```powershell
# En la PC origen
.\codex-migrator.ps1 importar -Output .\codex-bundle.zip
```

Luego copias estos archivos a la PC destino:

```text
codex-migrator.ps1
codex-bundle.zip
```

Y ejecutas:

```powershell
# En la PC destino
.\codex-migrator.ps1 instalar -Bundle .\codex-bundle.zip
```

---

## Características principales

- Detecta dinámicamente configuración de Codex CLI/App.
- Detecta MCPs configurados en Codex, incluso si no tienen archivos locales.
- Detecta MCPs custom/locales usando:
  - comandos;
  - argumentos;
  - rutas absolutas;
  - scripts `.py`, `.js`, `.exe`;
  - entornos virtuales;
  - `vendor_imports`;
  - carpetas fuera de ubicaciones estándar.
- Permite confirmar o corregir MCPs custom/locales antes de empaquetarlos.
- Migra:
  - configuración global de Codex;
  - MCPs;
  - skills;
  - plugins;
  - `vendor_imports`;
  - `.agents\skills`;
  - herramientas locales usadas por MCPs.
- Cifra secretos con contraseña.
- Genera logs de importación e instalación.
- Genera logs exclusivos de errores.
- Crea backups antes de modificar configuración existente.
- Resuelve conflictos uno por uno.
- Reutiliza extracciones previas del bundle para evitar repetir procesos largos.
- Permite hasta 3 intentos de contraseña durante instalación interactiva.
- Si se ejecuta desde Windows PowerShell 5.1, intenta relanzarse con PowerShell 7 o instalarlo vía `winget`.

---

## Requisitos

### Recomendado

- Windows 10/11.
- PowerShell 7.
- Internet en el equipo destino.
- `winget`.
- Node.js/npm si quieres instalar Codex CLI automáticamente.

### Compatibilidad con Windows PowerShell 5.1

El script puede iniciarse desde Windows PowerShell 5.1, pero para ejecutar importación/instalación real necesita PowerShell 7.

Si detecta Windows PowerShell 5.1:

1. busca `pwsh`;
2. si existe, pregunta si deseas relanzar el script con PowerShell 7;
3. si no existe, pregunta si deseas instalar PowerShell 7 con `winget`.

La ayuda sí funciona desde Windows PowerShell 5.1:

```powershell
.\codex-migrator.ps1 -Help
```

---

## Instalación

No requiere instalación como tal.

Clona o descarga el repositorio y ejecuta el script:

```powershell
git clone <URL-DEL-REPO>
cd <REPO>
.\codex-migrator.ps1 -Help
```

Si Windows bloquea la ejecución del script descargado:

```powershell
Unblock-File .\codex-migrator.ps1
```

Si tu política de ejecución lo requiere:

```powershell
powershell -ExecutionPolicy Bypass -File .\codex-migrator.ps1 -Help
```

O desde PowerShell 7:

```powershell
pwsh -ExecutionPolicy Bypass -File .\codex-migrator.ps1 -Help
```

---

## Uso rápido

### 1. Exportar desde el equipo origen

```powershell
.\codex-migrator.ps1 importar -Output .\codex-bundle.zip
```

Durante la exportación:

- se detectan MCPs;
- se detectan skills/plugins;
- se detectan herramientas locales;
- se muestran MCPs custom/locales para confirmar o corregir;
- se solicita una contraseña para cifrar secretos;
- se genera un bundle `.zip`.

### 2. Copiar al equipo destino

Copia:

```text
codex-migrator.ps1
codex-bundle.zip
```

### 3. Restaurar en el equipo destino

```powershell
.\codex-migrator.ps1 instalar -Bundle .\codex-bundle.zip
```

Durante la instalación:

- se verifica si Codex App ya existe;
- se verifica si Codex CLI ya existe;
- si faltan, se intenta instalar la última versión disponible;
- se restauran archivos no cifrados;
- se solicita la contraseña para restaurar secretos;
- se reescriben rutas del equipo origen hacia rutas del equipo destino;
- se validan MCPs y rutas locales.

---

## Modo no interactivo

Para automatizaciones:

```powershell
.\codex-migrator.ps1 importar `
  -Output .\codex-bundle.zip `
  -NonInteractive `
  -SecretPassword "MI_CLAVE"
```

```powershell
.\codex-migrator.ps1 instalar `
  -Bundle .\codex-bundle.zip `
  -NonInteractive `
  -SecretPassword "MI_CLAVE"
```

En modo `-NonInteractive`:

- se mantienen elementos existentes si hay conflicto;
- se importan elementos nuevos;
- no se hacen preguntas;
- los secretos solo se restauran si `-SecretPassword` es correcta.

---

## Parámetros

| Parámetro | Modo | Descripción |
|---|---|---|
| `importar` | origen | Genera un bundle portable. |
| `instalar` | destino | Restaura un bundle existente. |
| `-Output <ruta.zip>` | importar | Ruta del ZIP de salida. |
| `-Bundle <ruta.zip>` | instalar | Ruta del ZIP a restaurar. |
| `-NonInteractive` | ambos | Ejecuta con decisiones por defecto. |
| `-SecretPassword <texto>` | ambos | Contraseña para cifrar/descifrar secretos. |
| `-IncludeSessions` | importar | Incluye sesiones/historial de Codex. No recomendado por defecto. |
| `-VerboseLog` | ambos | Muestra más detalle en consola y logs. |
| `-Help` | ambos | Muestra ayuda rápida. |

También puedes usar:

```powershell
Get-Help .\codex-migrator.ps1 -Detailed
Get-Help .\codex-migrator.ps1 -Examples
```

---

## ¿Qué se exporta?

Por defecto se exporta:

- configuración global de Codex detectada;
- MCPs configurados;
- MCPs custom/locales confirmados;
- `AGENTS.md`;
- `SYSTEM_PROMPT.md`;
- reglas de Codex;
- skills de `.codex`;
- plugins de `.codex`;
- `vendor_imports`;
- skills globales de `.agents\skills`;
- herramientas locales usadas por MCPs;
- `auth.json` cifrado;
- configuración sensible cifrada.

---

## ¿Qué NO se exporta por defecto?

Por defecto se excluyen:

- logs históricos;
- sesiones;
- caches pesadas;
- bases SQLite de estado;
- archivos temporales.

Si realmente quieres incluir sesiones/historial:

```powershell
.\codex-migrator.ps1 importar -Output .\codex-bundle.zip -IncludeSessions
```

Úsalo con criterio: puede aumentar mucho el tamaño del bundle.

---

## Seguridad y secretos

Los secretos se cifran con contraseña.

El bundle puede incluir información sensible como:

- sesión de Codex;
- tokens de MCPs;
- claves API;
- configuración con variables de entorno;
- rutas internas de tu equipo;
- herramientas locales.

Recomendaciones:

- usa una contraseña fuerte;
- no subas `codex-bundle.zip` a GitHub;
- no compartas bundles sin revisar su contenido;
- elimina bundles antiguos si ya no los necesitas;
- no uses `-SecretPassword` en comandos que queden guardados en historial si eso te preocupa.

---

## Conflictos durante instalación

Si el destino ya tiene configuración previa, el migrador crea backups y pregunta qué hacer.

Para MCPs coincidentes:

- sobrescribir/actualizar;
- mantener existente;
- importar con nombre alternativo `<mcp>-imported`.

Para skills/plugins coincidentes:

- sobrescribir;
- mantener.

En modo `-NonInteractive`, el comportamiento por defecto es conservar lo existente e importar solo elementos nuevos.

---

## Reanudación después de error de contraseña

Durante instalación interactiva tienes hasta 3 intentos para ingresar la contraseña correcta.

Si fallas los 3 intentos:

- el proceso se cancela;
- los archivos ya copiados permanecen;
- se guarda estado de instalación;
- la próxima ejecución con el mismo bundle reutiliza la extracción previa;
- no vuelve a copiar payload no sensible ya restaurado;
- solo vuelve a pedir contraseña para completar `config.toml`, `auth.json` y secretos cifrados.

La cache de extracción se guarda en:

```text
%LOCALAPPDATA%\CodexMigrator\install-cache\<sha256-del-bundle>
```

---

## Logs

Cada ejecución genera logs en:

```text
logs\
```

Importación:

```text
logs\import-YYYYMMDD-HHMMSS.log
logs\import-errors-YYYYMMDD-HHMMSS.log
```

Instalación:

```text
logs\install-YYYYMMDD-HHMMSS.log
logs\install-errors-YYYYMMDD-HHMMSS.log
```

Los archivos `*-errors-*` contienen errores y excepciones.

---

## Archivos generados por el bundle

Un bundle contiene, entre otros:

```text
manifest.json
export-report.txt
encrypted/
payload/
logs/
```

### `manifest.json`

Describe:

- versión de esquema;
- Codex CLI/App detectados en origen;
- MCPs;
- estrategias de migración;
- rutas origen/destino;
- hashes de archivos;
- archivos cifrados;
- herramientas locales empaquetadas.

### `export-report.txt`

Resumen legible para usuario:

- MCPs detectados;
- MCPs empaquetados;
- MCPs reinstalables;
- MCPs remotos;
- rutas faltantes;
- secretos cifrados.

---

## Solución de problemas

### “No se puede ejecutar porque requiere PowerShell 7”

Ejecuta con PowerShell 7:

```powershell
pwsh -ExecutionPolicy Bypass -File .\codex-migrator.ps1 -Help
```

O deja que el script te pregunte si deseas instalar PowerShell 7 con `winget`.

### Contraseña incorrecta

Tienes 3 intentos en modo interactivo.

Si el proceso se cancela, vuelve a ejecutar:

```powershell
.\codex-migrator.ps1 instalar -Bundle .\codex-bundle.zip
```

El migrador reutilizará lo ya extraído y continuará con los secretos pendientes.

### La extracción tarda mucho

La primera vez puede tardar si el bundle es grande.

La siguiente ejecución con el mismo bundle reutiliza:

```text
%LOCALAPPDATA%\CodexMigrator\install-cache\<sha256-del-bundle>
```

### Un MCP local no funciona en el destino

Revisa:

- `export-report.txt`;
- `manifest.json`;
- logs de instalación;
- rutas dentro de `.codex\config.toml`;
- carpeta `.codex\migrated_tools`.

### El bundle pesa demasiado

Posibles causas:

- muchos plugins;
- `vendor_imports` grande;
- herramientas MCP locales pesadas;
- uso de `-IncludeSessions`.

---

## Buenas prácticas

- Ejecuta primero en modo interactivo.
- Revisa `export-report.txt`.
- No uses `-IncludeSessions` salvo que lo necesites.
- Guarda la contraseña del bundle en un gestor de contraseñas.
- Mantén una copia del bundle solo mientras sea necesaria.
- Verifica Codex App y Codex CLI después de restaurar.

---

## Desarrollo

El proyecto actualmente es un único script PowerShell:

```text
codex-migrator.ps1
```

La lógica está organizada en funciones:

- detección de Codex;
- detección de MCPs;
- empaquetado;
- cifrado/descifrado;
- restauración;
- resolución de conflictos;
- logs;
- cache/reanudación;
- compatibilidad con PowerShell 5.1/7.

---

## Cómo contribuir

Se aceptan PRs y forks.

Antes de enviar un PR:

1. Ejecuta validación sintáctica:

   ```powershell
   $tokens = $null
   $errors = $null
   [System.Management.Automation.Language.Parser]::ParseFile(
     (Resolve-Path .\codex-migrator.ps1),
     [ref]$tokens,
     [ref]$errors
   ) | Out-Null
   $errors
   ```

2. Prueba ayuda:

   ```powershell
   .\codex-migrator.ps1 -Help
   Get-Help .\codex-migrator.ps1 -Detailed
   ```

3. Si cambias importación o instalación, prueba con un entorno temporal antes de usar tu configuración real.

4. No subas bundles reales:

   ```text
   codex-bundle.zip
   *.zip
   logs/
   ```

---

## Ideas para futuras mejoras

- Tests automatizados con Pester.
- Modo `dry-run`.
- Reporte HTML.
- Validación más profunda de MCPs post-instalación.
- Soporte para perfiles de migración.
- Exclusiones configurables por archivo.
- Limpieza automática de caches antiguas.
- Soporte cross-platform si Codex App/CLI estabiliza rutas en otros sistemas.

---

## Aviso

Este proyecto migra configuración local de Codex en Windows. No es una herramienta oficial de OpenAI.

Úsalo revisando qué contiene tu configuración, especialmente si tu entorno incluye tokens, credenciales, MCPs privados o rutas internas.

