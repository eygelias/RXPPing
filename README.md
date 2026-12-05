# RXPPing

**Auto-`/ping` al targetear el objetivo del paso actual de RestedXP (RXPGuides).**
Para **WoW Forever**.

Cuando la guía te pide matar un mob o hablar con un NPC, este addon detecta cuál es el objetivo del paso activo y, **en cuanto lo targeteas**, lanza automáticamente el `/ping` que corresponde:

| Objetivo del paso | Ping automático |
|---|---|
| Mob hostil (`.mobs`) | `/ping Atacar` |
| NPC amistoso (`.target`) | `/ping Marcar` |
| Unitscan / quest mob | `/ping Atacar` (configurable) |
| Raro | `/ping Atacar` (configurable) |

## Por qué existe

La macro de objetivo de RXPGuides (`/targetexact Mob`) no hace `/ping`. Tienes que escribirlo a mano cada vez. RXPPing lo hace solo, **solo para el objetivo del paso actual de la guía** — no pings a mobs random.

## Sigilo

Funciona con mobs **en sigilo**: el ping se dispara al cambiar de objetivo (`PLAYER_TARGET_CHANGED`), no depende de nameplates. Si la macro `/targetexact` de RXP (o tu teclado) selecciona al mob en sigilo, RXPPing hace el ping.

## Instalación

1. Descarga el ZIP del [release](../../releases).
2. Descomprímelo en `World of Warcraft/_forever_/Interface/AddOns/`.
3. Debe quedar la carpeta `RXPPing/` con `RXPPing.lua` y `RXPPing.toc` dentro.
4. Reinicia el cliente y activa **RXPPing** en el menú de addons.

## Uso

Con la guía de RestedXP cargada y en un paso que pida un objetivo: **targetea al bicho** (con la macro de RXP, tab, o clic) y listo.

### Comandos

| Comando | Qué hace |
|---|---|
| `/rxpping` (o `/rpp`) | Activa / desactiva |
| `/rxpping ahora` | Ping manual al objetivo actual (si es de la guía) |
| `/rxpping test` | Ping de prueba |
| `/rxpping estado` | Estado y configuración |
| `/rxpping sonido on\|off` | Sonido al hacer ping |
| `/rxpping tipo <tipo> <ping>` | Cambia el ping de una categoría |
| `/rxpping ayuda` | Ayuda |

### Tipos de objetivo

`mob` · `friendly` · `unitscan` · `rare`

### Ejemplos

```
/rxpping tipo rare Alerta
/rxpping tipo friendly Marcar
/rxpping tipo unitscan Atacar
```

## Configuración por defecto

```
mob      → Atacar
friendly → Marcar
unitscan → Atacar
rare     → Atacar
```

Anti-spam: 3 s por unidad y 0.8 s entre pings. Se guarda por personaje (`SavedVariables`).

## Nota técnica (por qué va con botón seguro)

El slash \/ping\ del cliente es una acción reservada a la UI de Blizzard: si un addon lo llama desde su código (\SlashCmdList\ o \ChatEdit_SendText\), el juego lo bloquea con \ADDON_ACTION_BLOCKED\.

RXPPing lo ejecuta con un **botón seguro** (\SecureActionButtonTemplate\) cuyo \macrotext\ es \/ping Atacar\. El cliente lo trata como si lo hubiera tecleado el jugador, igual que hace RXP con \/tm\. Si estás en combate, el ping queda en cola y sale al terminar.

Además, RXPPing **engancha los botones de objetivo de RXP** para añadirles \/ping\ a su macro: al pulsarlos, targetea y hace ping en el mismo clic (aunque estés en combate).

## Requisitos

- Cliente **WoW Forever**.
- **RXPGuides / RestedXP** instalado (opcional pero necesario para detectar el paso de la guía).

## Cómo detecta el objetivo del paso

Lee las listas que RXPGuides mantiene para el paso activo:

```lua
RXP.targeting.GetCurrentTargets()
-- → targetList (amistosos), mobList (matar), unitscanList, rareTargets
```

Esas listas se actualizan solas cuando la guía avanza de paso. RXPPing solo escucha `PLAYER_TARGET_CHANGED` / `UPDATE_MOUSEOVER_UNIT` y compara el nombre (`::123456` se ignora).

## Licencia

MIT — ver `LICENSE`.
